import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import '../collaboration/status.dart' show timeLabel;
import 'controller.dart';

const _categories = {
  FactKind.FACT_NOTE: '笔记',
  FactKind.FACT_PREFERENCE: '偏好',
  FactKind.FACT_DECISION: '决定',
  FactKind.FACT_TODO: '待办',
};
const _resetHint = '聊天记录仍可查看。为避免旧内容再次进入模型，之后的私聊将从新的上下文开始。';

Future<void> privateFactsPanel(
  BuildContext context,
  WorkspaceController state,
) async {
  final book = state.privateFacts;
  if (book == null) return;
  await panel<void>(
    context,
    '私聊记忆',
    _Facts(state: state, thread: state.selected),
    width: 570,
  );
}

class _Facts extends StatefulWidget {
  const _Facts({required this.state, required this.thread});
  final WorkspaceController state;
  final String thread;

  @override
  State<_Facts> createState() => _FactsState();
}

class _FactsState extends State<_Facts> {
  WorkspaceController get state => widget.state;
  late Set<int> picked = state.selectedFacts.map((f) => f.id).toSet();
  late int revision = state.privateFacts!.revision;
  late String receiver = state.privateFacts!.recipient.binding;
  late int agentRevision = state.agent!.revision;
  String message = '';
  bool busy = false;

  bool get connected =>
      state.selected == widget.thread && state.privateFacts != null;

  void _reset() {
    if (!connected) return;
    picked = {};
    revision = state.privateFacts!.revision;
    receiver = state.privateFacts!.recipient.binding;
    agentRevision = state.agent!.revision;
  }

  Future<void> _guard(Future<void> Function() action) async {
    if (busy || !connected) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await action();
    } on ChatFailure catch (e) {
      message = e.message;
    } catch (_) {
      message = '未收到本机服务的确认，请重新打开私聊核对结果。';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _source(
    SavedFact fact, {
    bool edit = false,
    SavedFact? replace,
  }) => _guard(() async {
    final original = await state.readFactSource(
      widget.thread,
      revision,
      fact.source,
    );
    if (!mounted || !connected) return;
    if (original == null) {
      message = '这条记忆或来源已变化，请重新核对。';
      return;
    }
    final previous = replace ?? (fact.id > 0 ? fact : null);
    final result = await panel<FactEdit>(
      context,
      edit
          ? previous == null
                ? '确认保存记忆'
                : '修正记忆'
          : '查看原消息',
      _FactEditor(
        source: original,
        fact: fact,
        previous: previous,
        writable: edit,
        revision: revision,
      ),
      width: 490,
    );
    if (result == null || !mounted || !connected) return;
    if (await state.changeFact(widget.thread, result)) {
      _reset();
      message = previous == null ? '已保存到本机。' : '已修正，旧内容不会自动带入下一次回复。';
    } else {
      message = state.error.isEmpty ? '会话状态已变化，请重新核对。' : state.error;
    }
  });

  Future<void> _remove(SavedFact fact) => _guard(() async {
    if (!await confirm(context, '移除「${fact.title}」？', _resetHint, '移除记忆') ||
        !mounted ||
        !connected) {
      return;
    }
    final removed = await state.changeFact(
      widget.thread,
      FactEdit(id: fact.id, revision: revision),
      remove: true,
    );
    if (removed) {
      _reset();
      message = '已移除记忆。';
    } else {
      message = state.error.isEmpty ? '会话状态已变化，请重新核对。' : state.error;
    }
  });

  Future<void> _pickSource() async {
    final messages = [...state.older, ...state.book.messages].reversed
        .where((m) => m.state == ChatState.POSTED && m.text.trim().isNotEmpty)
        .toList();
    final original = await panel<ChatMessage>(
      context,
      '选择这次私聊的原消息',
      Builder(
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('这里列出已加载的消息。可先在私聊中加载更早的记录。', style: type(13, color: subtle)),
            for (final row in messages) ...[
              const SizedBox(height: 8),
              ListTile(
                key: ValueKey('source-${row.sequence}'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  row.text,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: type(14),
                ),
                subtitle: Text(
                  '${row.author.isEmpty ? '我' : row.name} · ${timeLabel(row.created, date: true)}',
                  style: type(12, color: subtle),
                ),
                trailing: const Icon(LucideIcons.chevronRight, size: 16),
                onTap: () => Navigator.pop(context, row),
              ),
              const Divider(),
            ],
          ],
        ),
      ),
      width: 490,
    );
    if (original == null || !mounted || !connected) return;
    final saved = state.privateFacts!.entries
        .where((f) => f.source == original.sequence)
        .firstOrNull;
    final text = original.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    await _source(
      saved ??
          SavedFact(
            source: original.sequence,
            text: String.fromCharCodes(text.runes.take(240)),
          ),
      edit: true,
    );
  }

  Widget _row(SavedFact fact, bool enabled) {
    final selected = picked.contains(fact.id);
    final suggestion = fact.id == 0;
    String key(String v) => v.replaceAll(RegExp(r'\s+'), '').toLowerCase();
    final conflict = suggestion
        ? state.privateFacts!.entries
              .where((item) => key(item.title) == key(fact.title))
              .firstOrNull
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 14),
        Row(
          children: [
            Label(_categories[fact.kind] ?? '笔记'),
            const SizedBox(width: 10),
            Expanded(
              child: Text(fact.title, style: type(15, weight: FontWeight.w600)),
            ),
            if (!suggestion)
              Checkbox(
                key: ValueKey('pick-fact-${fact.id}'),
                semanticLabel: '本次使用${fact.title}',
                value: selected,
                onChanged: !enabled || (!selected && picked.length >= 3)
                    ? null
                    : (_) {
                        setState(() {
                          if (selected) {
                            picked.remove(fact.id);
                          } else {
                            picked.add(fact.id);
                          }
                        });
                      },
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(fact.text, style: type(15, color: body, height: 1.55)),
        if (conflict != null) ...[
          const SizedBox(height: 6),
          Text(
            '已有同名记忆「${conflict.text}」。请核对后决定是否修正。',
            style: type(13, color: amber, height: 1.55),
          ),
        ],
        const SizedBox(height: 5),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 5,
          children: [
            Text(
              '${timeLabel(fact.sourceCreated, date: true)} · 消息 #${fact.source}',
              style: type(12, color: subtle),
            ),
            if (suggestion)
              TextButton(
                key: ValueKey('review-fact-${fact.source}'),
                onPressed: enabled
                    ? () => _source(fact, edit: true, replace: conflict)
                    : null,
                child: Text(conflict == null ? '核对并保存' : '对照修正'),
              )
            else ...[
              TextButton(
                onPressed: enabled ? () => _source(fact) : null,
                child: const Text('原消息'),
              ),
              TextButton(
                onPressed: enabled ? () => _source(fact, edit: true) : null,
                child: const Text('修正'),
              ),
              IconButton(
                tooltip: '移除记忆',
                onPressed: enabled ? () => _remove(fact) : null,
                icon: const Icon(LucideIcons.trash2, size: 16, color: subtle),
              ),
            ],
          ],
        ),
        const Divider(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state,
    builder: (context, _) {
      if (!connected) return const Text('私聊已切换或服务已断开，请关闭后重新选择。');
      final book = state.privateFacts!;
      final agent = state.agent!;
      final changed =
          book.revision != revision ||
          agent.revision != agentRevision ||
          book.recipient.binding != receiver;
      if (changed && !busy) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('记忆、智能体或模型接收方已变化。请核对后重新选择。'),
            TextButton(
              onPressed: () => setState(_reset),
              child: const Text('重新核对'),
            ),
          ],
        );
      }
      final enabled = state.ready && !state.generating && !busy;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '仅限本机 · ${agent.member.name}',
            style: type(17, weight: FontWeight.w600),
          ),
          const SizedBox(height: 5),
          Text(
            '记忆不会自动带入其他回复。勾选最多 3 条，只用于即将发送的这条消息。',
            style: type(14, color: subtle, height: 1.55),
          ),
          const SizedBox(height: 10),
          DecoratedBox(
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.all(13),
              child: Text(
                '接收方 · ${book.recipient.label}\n${book.recipient.external ? '发送时，选中的记忆将随提问发给此模型接口。' : '选中的记忆将随提问交给本机模型。'}',
                style: type(13, color: body, height: 1.6),
              ),
            ),
          ),
          if (message.isNotEmpty || state.generating)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                state.generating ? '请等回复结束或停止后再操作。' : message,
                style: type(13, color: amber, height: 1.5),
              ),
            ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '已保存 · ${book.entries.length} / 24',
                style: type(14, weight: FontWeight.w600),
              ),
              TextButton.icon(
                onPressed: enabled && state.book.messages.isNotEmpty
                    ? _pickSource
                    : null,
                icon: const Icon(LucideIcons.plus, size: 16),
                label: const Text('从消息保存'),
              ),
            ],
          ),
          const Divider(),
          if (book.entries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 15),
              child: Text(
                '还没有记忆。选择一条消息，核对后再保存。',
                style: type(14, color: muted),
              ),
            ),
          for (final fact in book.entries) _row(fact, enabled),
          if (book.suggestions.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text('待确认 · 从最近的消息中提取', style: type(14, weight: FontWeight.w600)),
            for (final fact in book.suggestions) _row(fact, enabled),
          ],
          const SizedBox(height: 18),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 6,
            children: [
              if (picked.isNotEmpty)
                TextButton(
                  onPressed: enabled ? () => setState(picked.clear) : null,
                  child: const Text('清空选择'),
                ),
              FilledButton(
                onPressed: !enabled
                    ? null
                    : () {
                        if (state.chooseFacts(
                          widget.thread,
                          book,
                          agent.revision,
                          picked,
                        )) {
                          Navigator.pop(context);
                        }
                      },
                child: Text(
                  picked.isEmpty ? '不带入记忆' : '本次使用 ${picked.length} 条',
                ),
              ),
            ],
          ),
        ],
      );
    },
  );
}

class _FactEditor extends StatefulWidget {
  const _FactEditor({
    required this.source,
    required this.fact,
    required this.previous,
    required this.writable,
    required this.revision,
  });
  final ChatMessage source;
  final SavedFact fact;
  final SavedFact? previous;
  final bool writable;
  final int revision;
  @override
  State<_FactEditor> createState() => _FactEditorState();
}

class _FactEditorState extends State<_FactEditor> {
  late String title = widget.fact.title;
  late String text = widget.fact.text;
  late FactKind kind = widget.fact.kind;

  @override
  Widget build(BuildContext context) {
    final original = widget.source;
    final previous = widget.previous;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${original.author.isEmpty ? '我' : original.name} · ${timeLabel(original.created, date: true)} · 消息 #${original.sequence}',
          style: type(13, color: subtle),
        ),
        const SizedBox(height: 9),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(12),
          ),
          child: SelectableText(
            original.text,
            style: type(14, color: body, height: 1.6),
          ),
        ),
        if (previous != null) ...[
          const SizedBox(height: 14),
          Text('已保存 · ${previous.title}', style: type(13, color: subtle)),
          const SizedBox(height: 4),
          Text(previous.text, style: type(14, height: 1.5)),
        ],
        if (widget.writable) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final item in _categories.entries)
                ChoiceChip(
                  label: Text(item.value),
                  selected: kind == item.key,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => kind = item.key),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const ValueKey('fact-title'),
            initialValue: title,
            maxLength: 32,
            decoration: const InputDecoration(labelText: '记忆标题'),
            onChanged: (v) => setState(() => title = v.trim()),
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const ValueKey('fact-body'),
            initialValue: text,
            maxLength: 240,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: '保存的内容',
              helperText: '仅保存这段文字，原消息用于核对。',
            ),
            onChanged: (v) => setState(() => text = v.trim()),
          ),
          if (previous != null)
            Text(_resetHint, style: type(13, color: amber, height: 1.6)),
          const SizedBox(height: 12),
          FilledButton(
            onPressed:
                title.isEmpty ||
                    text.isEmpty ||
                    RegExp(r'[\r\n\t]').hasMatch(text)
                ? null
                : () => Navigator.pop(
                    context,
                    FactEdit(
                      id: previous?.id ?? 0,
                      revision: widget.revision,
                      source: original.sequence,
                      kind: kind,
                      title: title,
                      text: text,
                    ),
                  ),
            child: Text(previous == null ? '确认保存' : '确认修正'),
          ),
        ],
      ],
    );
  }
}

class FactButton extends StatelessWidget {
  const FactButton(this.state, {super.key});
  final WorkspaceController state;

  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('private-facts'),
    tooltip: '私聊记忆',
    icon: Badge(
      isLabelVisible: state.privateFacts?.suggestions.isNotEmpty == true,
      backgroundColor: accent,
      child: const Icon(LucideIcons.bookmark, size: 18, color: forest),
    ),
    onPressed: state.ready ? () => privateFactsPanel(context, state) : null,
  );
}

class FactSummary extends StatelessWidget {
  const FactSummary(this.state, {super.key});
  final WorkspaceController state;

  @override
  Widget build(BuildContext context) {
    final facts = state.selectedFacts;
    final book = state.privateFacts;
    if (facts.isEmpty || book == null) return const SizedBox.shrink();
    final summary = facts
        .map((fact) => '${fact.title} · ${fact.text}')
        .join('\n');
    return Row(
      children: [
        Expanded(
          child: TextButton(
            onPressed: state.ready
                ? () => privateFactsPanel(context, state)
                : null,
            style: TextButton.styleFrom(alignment: Alignment.centerLeft),
            child: Text(
              '本次使用 ${facts.length} 条 · ${book.recipient.label}\n$summary',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: type(12, color: forest, height: 1.5),
            ),
          ),
        ),
        IconButton(
          tooltip: '清空本次记忆',
          onPressed: state.ready ? state.clearFacts : null,
          icon: const Icon(LucideIcons.x, size: 16),
        ),
      ],
    );
  }
}
