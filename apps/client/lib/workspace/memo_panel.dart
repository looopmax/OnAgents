import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'controller.dart';

Future<void> showGroupMemo(BuildContext context, WorkspaceController state) =>
    panel<void>(context, '协同备忘录', MemoPanel(controller: state), width: 680);

const _statuses = ['planned', 'doing', 'blocked', 'done', 'cancelled'];

String memoStatusLabel(String status) => switch (status) {
  'planned' => '计划中',
  'doing' => '进行中',
  'blocked' => '受阻',
  'done' => '已完成',
  'cancelled' => '已取消',
  _ => status,
};

Color _statusColor(String status) => switch (status) {
  'doing' => accent,
  'blocked' => danger,
  'done' => teal,
  'cancelled' => muted,
  _ => amber,
};

String _clock(int seconds) {
  final time = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  final hh = time.hour.toString().padLeft(2, '0');
  final mm = time.minute.toString().padLeft(2, '0');
  return '$hh:$mm';
}

class MemoPanel extends StatefulWidget {
  const MemoPanel({super.key, required this.controller});
  final WorkspaceController controller;

  @override
  State<MemoPanel> createState() => _MemoPanelState();
}

class _MemoPanelState extends State<MemoPanel> {
  String mode = 'list';
  String? detailId;
  GroupMemoWorkDetail? detail;
  bool detailLoading = false;
  bool detailBusy = false;
  String? detailError;
  bool showArchived = false;
  TextEditingController? mainText;
  int mainBaseRev = 0;
  bool mainSaving = false;
  String? mainError;
  GroupMemoWorkDetail? formInitial;
  int formBaseRev = 0;
  String formCancelMode = 'list';
  final commentText = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChange);
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChange);
    mainText?.dispose();
    commentText.dispose();
    super.dispose();
  }

  void _notifyPending() {
    if (!mounted ||
        widget.controller.groupMemo?.pendingRequest.isEmpty != false) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已提交到调度设备，等待同步确认')));
  }

  void _editMain(GroupMemoView memo) {
    mainText?.dispose();
    mainText = TextEditingController(text: memo.mainText);
    mainBaseRev = memo.mainRev;
    setState(() {
      mode = 'mainEdit';
      mainError = null;
      mainSaving = false;
    });
  }

  Future<void> _saveMain() async {
    final memo = widget.controller.groupMemo;
    final input = mainText;
    if (memo == null || input == null || mainSaving) return;
    setState(() {
      mainSaving = true;
      mainError = null;
    });
    final ok = await widget.controller.saveMemoMain(
      text: input.text,
      baseRev: mainBaseRev,
    );
    if (!mounted) return;
    if (ok) {
      mainText?.dispose();
      mainText = null;
      setState(() {
        mainSaving = false;
        mode = 'list';
      });
      _notifyPending();
    } else {
      setState(() {
        mainSaving = false;
        mainError = widget.controller.error.isNotEmpty
            ? widget.controller.error
            : '暂时无法保存主备忘录，请稍后重试。';
      });
    }
  }

  Future<void> _openDetail(String docId) async {
    setState(() {
      mode = 'detail';
      detailId = docId;
      detail = null;
      detailLoading = true;
      detailError = null;
    });
    final loaded = await widget.controller.readMemoDoc(docId);
    if (!mounted || mode != 'detail' || detailId != docId) return;
    setState(() {
      detailLoading = false;
      detail = loaded;
      detailError = loaded == null
          ? (widget.controller.error.isNotEmpty
                ? widget.controller.error
                : '暂时无法读取工作文档。')
          : null;
    });
  }

  Future<void> _refreshDetail() async {
    final id = detailId;
    if (id == null || detailLoading) return;
    setState(() => detailLoading = true);
    final loaded = await widget.controller.readMemoDoc(id);
    if (!mounted || mode != 'detail' || detailId != id) return;
    setState(() {
      detailLoading = false;
      if (loaded != null) detail = loaded;
      detailError = loaded == null ? widget.controller.error : null;
    });
  }

  Future<void> _addComment() async {
    final d = detail;
    final text = commentText.text.trim();
    if (d == null || detailBusy || text.isEmpty) return;
    setState(() {
      detailBusy = true;
      detailError = null;
    });
    final ok = await widget.controller.saveMemoWork(
      docId: d.docId,
      title: '',
      status: '',
      addComment: text,
    );
    if (!mounted) return;
    setState(() => detailBusy = false);
    if (ok) {
      commentText.clear();
      _notifyPending();
      await _refreshDetail();
    } else {
      setState(() {
        detailError = widget.controller.error.isNotEmpty
            ? widget.controller.error
            : '留言提交失败，请稍后重试。';
      });
    }
  }

  Future<void> _linkMessage() async {
    final d = detail;
    if (d == null || detailBusy) return;
    final all = widget.controller.book.messages
        .where((m) => m.text.trim().isNotEmpty)
        .toList()
        .reversed
        .take(20)
        .toList();
    if (all.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前群聊暂无可关联的消息。')));
      return;
    }
    final picked = await panel<ChatMessage>(
      context,
      '关联群消息',
      _LinkPicker(all),
      width: 480,
    );
    if (picked == null || !mounted) return;
    setState(() {
      detailBusy = true;
      detailError = null;
    });
    final ok = await widget.controller.saveMemoWork(
      docId: d.docId,
      title: '',
      linkSeq: picked.sequence,
    );
    if (!mounted) return;
    setState(() => detailBusy = false);
    if (ok) {
      _notifyPending();
      await _refreshDetail();
    } else {
      setState(() {
        detailError = widget.controller.error.isNotEmpty
            ? widget.controller.error
            : '关联消息失败，请稍后重试。';
      });
    }
  }

  void _openWorkForm({GroupMemoWorkDetail? initial, String cancelTo = 'list'}) {
    final summaries = widget.controller.groupMemo?.docs;
    GroupMemoWorkSummary? summary;
    if (initial != null) {
      summary = summaries?.where((d) => d.docId == initial.docId).firstOrNull;
    }
    setState(() {
      formInitial = initial;
      formBaseRev = initial?.revision ?? summary?.revision ?? 0;
      formCancelMode = cancelTo;
      mode = 'workForm';
    });
  }

  List<GroupMemoWorkSummary> _visibleDocs(GroupMemoView memo) {
    final list = [
      for (final d in memo.docs)
        if (showArchived || !d.archived) d,
    ];
    int rank(GroupMemoWorkSummary d) {
      if (d.archived) return 4;
      return switch (d.status) {
        'doing' || 'blocked' || 'planned' => 0,
        'done' || 'cancelled' => 1,
        _ => 2,
      };
    }

    final indexed = list.indexed.toList()
      ..sort((a, b) {
        final byRank = rank(a.$2).compareTo(rank(b.$2));
        return byRank != 0 ? byRank : a.$1.compareTo(b.$1);
      });
    return [for (final e in indexed) e.$2];
  }

  String _ownerLabel(String id) {
    if (id.isEmpty) return '未分配';
    final participants = widget.controller.group?.participants ?? [];
    for (final p in participants) {
      if (p.id == id && p.name.isNotEmpty) return p.name;
    }
    return id;
  }

  Widget _chip(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      label,
      style: type(12, color: color, weight: FontWeight.w600),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final memo = widget.controller.groupMemo;
    if (memo == null) {
      return Text('当前群聊备忘录暂不可用，请重新打开会话。', style: type(14, color: subtle));
    }
    if (mode == 'mainEdit') return _buildMainEdit(memo);
    if (mode == 'workForm') {
      return _WorkForm(
        key: ValueKey(formInitial?.docId ?? 'new'),
        controller: widget.controller,
        initial: formInitial,
        baseRev: formBaseRev,
        onCancel: () => setState(() => mode = formCancelMode),
        onSaved: () {
          setState(() => mode = 'list');
          _notifyPending();
        },
      );
    }
    if (mode == 'detail') return _buildDetail(memo);
    return _buildList(memo);
  }

  Widget _buildMainEdit(GroupMemoView memo) {
    final input = mainText!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('编辑主备忘录', style: type(16, weight: FontWeight.w600)),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('memo-main-input'),
          controller: input,
          enabled: !mainSaving,
          minLines: 6,
          maxLines: 16,
          decoration: const InputDecoration(
            hintText: '记录本群需要共同维护的上下文、约定与当前重点',
            alignLabelWithHint: true,
          ),
        ),
        if (mainError != null || widget.controller.error.isNotEmpty) ...[
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            child: Text(
              mainError ??
                  (widget.controller.error.isNotEmpty
                      ? widget.controller.error
                      : ''),
              style: type(13, color: danger),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('memo-reload-main'),
              onPressed: mainSaving
                  ? null
                  : () {
                      final latest = widget.controller.groupMemo;
                      setState(() {
                        input.text = latest?.mainText ?? input.text;
                        mainBaseRev = latest?.mainRev ?? mainBaseRev;
                        mainError = null;
                        widget.controller.clearError();
                      });
                    },
              child: const Text('重新加载最新内容'),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 10,
          runSpacing: 8,
          children: [
            TextButton(
              onPressed: mainSaving
                  ? null
                  : () {
                      mainText?.dispose();
                      mainText = null;
                      setState(() {
                        mode = 'list';
                        widget.controller.clearError();
                      });
                    },
              child: const Text('取消'),
            ),
            FilledButton(
              key: const ValueKey('memo-save-main'),
              onPressed: mainSaving ? null : _saveMain,
              child: Text(mainSaving ? '保存中…' : '保存主备忘录'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildList(GroupMemoView memo) {
    final docs = _visibleDocs(memo);
    final pending = memo.pendingRequest.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Switch(
                  key: const ValueKey('memo-enable-switch'),
                  value: memo.enabled,
                  onChanged: widget.controller.saving
                      ? null
                      : (v) => widget.controller.setMemoEnabled(v),
                ),
                const SizedBox(width: 6),
                Text('在 agent 会话中共享备忘录', style: type(13, color: body)),
              ],
            ),
            Text('版本 ${memo.boardRev}', style: type(12, color: subtle)),
            if (pending) _chip('提交中', amber),
          ],
        ),
        if (!memo.writable)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('调度设备离线，暂时只能查看', style: type(12, color: amber)),
          ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: Text(
                '主备忘录',
                style: type(15, weight: FontWeight.w600, color: body),
              ),
            ),
            TextButton(
              key: const ValueKey('memo-edit-main'),
              onPressed: () => _editMain(memo),
              child: const Text('编辑'),
            ),
          ],
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: line),
          ),
          child: SelectableText(
            memo.mainText.isEmpty ? '暂无主备忘录内容' : memo.mainText,
            style: type(
              14,
              color: memo.mainText.isEmpty ? subtle : ink,
              height: 1.6,
            ),
          ),
        ),
        const SizedBox(height: 18),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          spacing: 10,
          runSpacing: 6,
          children: [
            Text(
              '工作索引（${docs.length}）',
              style: type(15, weight: FontWeight.w600, color: body),
            ),
            FilledButton.tonalIcon(
              key: const ValueKey('memo-add-work'),
              onPressed: () => _openWorkForm(),
              icon: Icon(LucideIcons.plus, size: 15),
              label: const Text('新建工作文档'),
            ),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Checkbox(
              key: const ValueKey('memo-show-archived'),
              value: showArchived,
              onChanged: (v) => setState(() => showArchived = v ?? false),
            ),
            GestureDetector(
              onTap: () => setState(() => showArchived = !showArchived),
              child: Text('显示已归档', style: type(13, color: body)),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (docs.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text('暂无工作文档', style: type(13, color: subtle)),
          )
        else
          for (final d in docs) _workCard(d),
        const SizedBox(height: 12),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(
            '最近动态',
            style: type(14, weight: FontWeight.w600, color: body),
          ),
          children: [
            if (memo.recentLog.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text('暂无记录', style: type(12, color: subtle)),
              )
            else
              for (final log in memo.recentLog)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '${log.actorName} · ${log.action} · ${_clock(log.created)}',
                        style: type(
                          12,
                          color: log.ok ? body : danger,
                          weight: FontWeight.w600,
                        ),
                      ),
                      if (log.detail.isNotEmpty)
                        Text(
                          log.detail,
                          style: type(12, color: log.ok ? subtle : danger),
                        ),
                    ],
                  ),
                ),
          ],
        ),
      ],
    );
  }

  Widget _workCard(GroupMemoWorkSummary d) {
    final snippet = d.progress.isNotEmpty ? d.progress : d.planExcerpt;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: paper,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: line),
          borderRadius: BorderRadius.circular(10),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('memo-work-card-${d.docId}'),
          onTap: () => _openDetail(d.docId),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _chip(memoStatusLabel(d.status), _statusColor(d.status)),
                    Text(
                      d.ownerName.isNotEmpty
                          ? d.ownerName
                          : _ownerLabel(d.ownerAgent),
                      style: type(12, color: body),
                    ),
                    if (d.archived) _chip('已归档', muted),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  d.title,
                  style: type(14, weight: FontWeight.w600, color: ink),
                ),
                if (snippet.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    snippet,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type(12, color: subtle),
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  '留言 ${d.commentCount} · 关联 ${d.linkCount}',
                  style: type(11, color: muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDetail(GroupMemoView memo) {
    final d = detail;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            TextButton.icon(
              key: const ValueKey('memo-back-list'),
              onPressed: () => setState(() {
                mode = 'list';
                detail = null;
                detailId = null;
                detailError = null;
              }),
              icon: Icon(LucideIcons.arrowLeft, size: 16),
              label: const Text('返回列表'),
            ),
            const Spacer(),
            if (detailLoading)
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
        if (d == null) ...[
          const SizedBox(height: 20),
          Center(
            child: detailLoading
                ? const CircularProgressIndicator()
                : Text(
                    detailError ?? '未找到工作文档',
                    style: type(13, color: subtle),
                  ),
          ),
          if (!detailLoading && detailError != null) ...[
            const SizedBox(height: 12),
            TextButton(
              onPressed: () {
                final id = detailId;
                if (id != null) _openDetail(id);
              },
              child: const Text('重试'),
            ),
          ],
        ] else ...[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _chip(memoStatusLabel(d.status), _statusColor(d.status)),
              Text(_ownerLabel(d.ownerAgent), style: type(12, color: body)),
              if (d.archived) _chip('已归档', muted),
            ],
          ),
          const SizedBox(height: 8),
          SelectableText(
            d.title,
            style: type(18, weight: FontWeight.w700, color: ink),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                key: const ValueKey('memo-edit-work'),
                onPressed: () => _openWorkForm(initial: d, cancelTo: 'detail'),
                child: const Text('编辑'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('memo-link-message'),
                onPressed: detailBusy ? null : _linkMessage,
                icon: Icon(LucideIcons.link, size: 15),
                label: const Text('关联群消息'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _section('计划', d.plan.isEmpty ? '暂无计划' : d.plan),
          _section('最新进展', d.progress.isEmpty ? '暂无进展' : d.progress),
          Text(
            '备注 / 交接留言',
            style: type(13, color: body, weight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          if (d.notes.isEmpty)
            Text('暂无备注', style: type(13, color: subtle))
          else
            for (final line in d.notes.split('\n'))
              if (line.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: SelectableText(line, style: type(13, color: ink)),
                ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('memo-comment-input'),
            controller: commentText,
            enabled: !detailBusy,
            minLines: 1,
            maxLines: 4,
            decoration: const InputDecoration(labelText: '写留言 / 交接'),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonal(
              key: const ValueKey('memo-add-comment'),
              onPressed: detailBusy ? null : _addComment,
              child: const Text('添加备注'),
            ),
          ),
          if (detailError != null) ...[
            const SizedBox(height: 8),
            Text(detailError!, style: type(12, color: danger)),
          ],
          const SizedBox(height: 18),
          Text(
            '关联引用（${d.links.length}）',
            style: type(13, color: body, weight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          if (d.links.isEmpty)
            Text('暂无关联内容', style: type(12, color: subtle))
          else
            for (var i = 0; i < d.links.length; i++) _linkCard(d.links[i], i),
        ],
      ],
    );
  }

  Widget _section(String label, String content) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: type(13, color: body, weight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        SelectableText(content, style: type(13, color: ink, height: 1.6)),
      ],
    ),
  );

  Widget _linkCard(GroupMemoLink link, int index) {
    final match = widget.controller.book.messages
        .where((m) => m.sequence == link.seq && m.text.isNotEmpty)
        .firstOrNull;
    final full = match != null
        ? '${match.name}：${match.text}'
        : (link.excerpt.isNotEmpty ? link.excerpt : link.label);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: surface,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: line),
          borderRadius: BorderRadius.circular(8),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('memo-link-$index'),
          onTap: () => panel<void>(
            context,
            link.label.isEmpty ? '关联内容' : link.label,
            SelectableText(full, style: type(14, color: body, height: 1.7)),
            width: 480,
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  link.label.isNotEmpty ? link.label : '引用 #${link.seq}',
                  style: type(13, weight: FontWeight.w600, color: accent),
                ),
                if (link.excerpt.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    link.excerpt,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: type(12, color: subtle),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LinkPicker extends StatelessWidget {
  const _LinkPicker(this.messages);
  final List<ChatMessage> messages;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('选择一条要关联的群消息', style: type(13, color: subtle)),
      const SizedBox(height: 10),
      for (final m in messages)
        ListTile(
          key: ValueKey('memo-link-candidate-${m.sequence}'),
          contentPadding: EdgeInsets.zero,
          title: Text(
            '#${m.sequence} ${m.name}',
            style: type(12, color: body, weight: FontWeight.w600),
          ),
          subtitle: Text(
            m.text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: type(13, color: ink),
          ),
          onTap: () => Navigator.of(context).pop(m),
        ),
    ],
  );
}

class _WorkForm extends StatefulWidget {
  const _WorkForm({
    super.key,
    required this.controller,
    required this.baseRev,
    required this.onCancel,
    required this.onSaved,
    this.initial,
  });

  final WorkspaceController controller;
  final GroupMemoWorkDetail? initial;
  final int baseRev;
  final VoidCallback onCancel;
  final VoidCallback onSaved;

  @override
  State<_WorkForm> createState() => _WorkFormState();
}

class _WorkFormState extends State<_WorkForm> {
  late final title = TextEditingController(text: widget.initial?.title ?? '');
  late final plan = TextEditingController(text: widget.initial?.plan ?? '');
  late final progress = TextEditingController(
    text: widget.initial?.progress ?? '',
  );
  late String owner = widget.initial?.ownerAgent ?? '';
  late String status = _statuses.contains(widget.initial?.status)
      ? widget.initial!.status
      : 'planned';
  late bool archived = widget.initial?.archived ?? false;
  bool busy = false;
  String? message;

  @override
  void initState() {
    super.initState();
    final participants = widget.controller.group?.participants ?? [];
    if (owner.isEmpty && participants.isNotEmpty) {
      owner = participants.first.id;
    }
  }

  @override
  void dispose() {
    title.dispose();
    plan.dispose();
    progress.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final value = title.text.trim();
    if (value.isEmpty || value.runes.length > 60) {
      setState(() => message = '请输入 1 至 60 个字符的标题。');
      return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    final ok = await widget.controller.saveMemoWork(
      docId: widget.initial?.docId ?? '',
      title: value,
      status: status,
      plan: plan.text,
      progress: progress.text,
      ownerAgent: owner,
      baseRev: widget.baseRev,
      archived: archived,
    );
    if (!mounted) return;
    setState(() => busy = false);
    if (ok) {
      widget.onSaved();
    } else {
      setState(() {
        message = widget.controller.error.isNotEmpty
            ? widget.controller.error
            : '暂时无法保存工作文档，请稍后重试。';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final participants = widget.controller.group?.participants ?? [];
    final ownerItems = <DropdownMenuItem<String>>[
      for (final p in participants)
        DropdownMenuItem(value: p.id, child: Text(p.name)),
      if (owner.isNotEmpty && !participants.any((p) => p.id == owner))
        DropdownMenuItem(value: owner, child: Text(owner)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.initial == null ? '新建工作文档' : '编辑工作文档',
          style: type(16, weight: FontWeight.w600),
        ),
        const SizedBox(height: 14),
        FormBlock(
          '标题',
          TextField(
            key: const ValueKey('memo-work-title'),
            controller: title,
            enabled: !busy,
            maxLength: 60,
            decoration: const InputDecoration(hintText: '1 至 60 个字符'),
          ),
        ),
        FormBlock(
          '负责成员',
          DropdownButtonFormField<String>(
            key: const ValueKey('memo-work-owner'),
            initialValue: owner.isEmpty ? null : owner,
            isExpanded: true,
            items: ownerItems,
            onChanged: busy ? null : (v) => setState(() => owner = v ?? ''),
          ),
        ),
        FormBlock(
          '状态',
          DropdownButtonFormField<String>(
            initialValue: status,
            isExpanded: true,
            items: [
              for (final s in _statuses)
                DropdownMenuItem(value: s, child: Text(memoStatusLabel(s))),
            ],
            onChanged: busy
                ? null
                : (v) => setState(() => status = v ?? 'planned'),
          ),
        ),
        FormBlock(
          '计划',
          TextField(
            key: const ValueKey('memo-work-plan'),
            controller: plan,
            enabled: !busy,
            minLines: 3,
            maxLines: 8,
          ),
        ),
        FormBlock(
          '最新进展',
          TextField(
            key: const ValueKey('memo-work-progress'),
            controller: progress,
            enabled: !busy,
            minLines: 2,
            maxLines: 6,
          ),
        ),
        Row(
          children: [
            Expanded(
              child: Text('归档此工作文档', style: type(13, color: body)),
            ),
            Switch(
              key: const ValueKey('memo-work-archived'),
              value: archived,
              onChanged: busy
                  ? null
                  : (v) async {
                      if (!v) {
                        setState(() => archived = false);
                        return;
                      }
                      final yes = await confirm(
                        context,
                        '归档工作文档？',
                        '归档后默认从列表隐藏，可勾选「显示已归档」查看。',
                        '确认归档',
                      );
                      if (!mounted) return;
                      if (yes) setState(() => archived = true);
                    },
            ),
          ],
        ),
        if (message != null || widget.controller.error.isNotEmpty) ...[
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Text(
              message ?? widget.controller.error,
              style: type(13, color: danger),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 10,
          runSpacing: 8,
          children: [
            TextButton(
              onPressed: busy ? null : widget.onCancel,
              child: const Text('取消'),
            ),
            FilledButton(
              key: const ValueKey('memo-save-work'),
              onPressed: busy ? null : _save,
              child: Text(busy ? '保存中…' : '保存工作文档'),
            ),
          ],
        ),
      ],
    );
  }
}
