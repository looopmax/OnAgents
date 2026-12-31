import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

/// This widget knows only the declarative UI protocol. It cannot call a tool,
/// approve access, navigate, or read any application state.
class AgentSurface extends StatefulWidget {
  const AgentSurface({
    super.key,
    required this.surface,
    required this.onSubmit,
    this.enabled = true,
  });

  final UiSurface surface;
  final ValueChanged<UiEvent> onSubmit;
  final bool enabled;

  @override
  State<AgentSurface> createState() => _AgentSurfaceState();
}

class _AgentSurfaceState extends State<AgentSurface> {
  final _form = GlobalKey<FormState>();
  final _text = <int, String>{};
  final _choices = <int, Set<int>>{};
  final _toggles = <int, bool>{};
  String? _error;

  @override
  void didUpdateWidget(AgentSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.surface.id != widget.surface.id) {
      _text.clear();
      _choices.clear();
      _toggles.clear();
      _error = null;
    }
  }

  bool get _supported {
    final s = widget.surface;
    return s.version == 1 &&
        s.id.isNotEmpty &&
        s.fields.length <= 6 &&
        s.actions.isNotEmpty &&
        s.actions.length <= 3 &&
        s.fields.map((f) => f.id).toSet().length == s.fields.length &&
        s.fields.every(
          (f) =>
              f.kind != UiKind.UNSPECIFIED &&
              f.id > 0 &&
              (f.kind == UiKind.SINGLE || f.kind == UiKind.MULTIPLE
                  ? f.options.length >= 2 && f.options.length <= 6
                  : f.options.isEmpty),
        );
  }

  void _submit(int action) {
    if (!widget.enabled || !_supported) return;
    final answers = <UiAnswer>[];
    var total = 0;
    String? error;
    for (final f in widget.surface.fields) {
      switch (f.kind) {
        case UiKind.TEXT:
        case UiKind.PARAGRAPH:
          final value = (_text[f.id] ?? '').trim();
          total += value.runes.length;
          if (value.isNotEmpty) {
            answers.add(UiAnswer(fieldId: f.id, text: value));
          }
        case UiKind.SINGLE:
        case UiKind.MULTIPLE:
          final selection = (_choices[f.id] ?? {}).toList()..sort();
          if (selection.isNotEmpty) {
            answers.add(
              UiAnswer(
                fieldId: f.id,
                selection: UiSelection(indices: selection),
              ),
            );
          } else if (f.required) {
            error ??= '请为「${f.label}」选择一项。';
          }
        case UiKind.TOGGLE:
          answers.add(
            UiAnswer(fieldId: f.id, checked: _toggles[f.id] ?? false),
          );
        default:
          break;
      }
    }
    if (total > 1200) error = '所有文字合计最多 1,200 个字符。';
    setState(() => _error = error);
    if (!_form.currentState!.validate() || error != null) return;
    widget.onSubmit(
      UiEvent(
        version: 1,
        surfaceId: widget.surface.id,
        action: action,
        answers: answers,
      ),
    );
  }

  Widget _field(UiField f) {
    final label = Text(
      '${f.label}${f.required && f.kind != UiKind.TOGGLE ? ' *' : ''}',
      style: type(14, weight: FontWeight.w600, height: 1.45),
    );
    if (f.kind == UiKind.NOTE) {
      return Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(f.label, style: type(14, color: body, height: 1.55)),
      );
    }
    if (f.kind == UiKind.TOGGLE) {
      return SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        title: label,
        value: _toggles[f.id] ?? false,
        onChanged: widget.enabled
            ? (value) => setState(() => _toggles[f.id] = value)
            : null,
      );
    }
    final paragraph = f.kind == UiKind.PARAGRAPH;
    final multiple = f.kind == UiKind.MULTIPLE;
    final selection = _choices.putIfAbsent(f.id, () => <int>{});
    final limit = paragraph ? 800 : 160;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        label,
        const SizedBox(height: 8),
        if (f.kind == UiKind.TEXT || paragraph)
          TextFormField(
            key: ValueKey('agent-text-${widget.surface.id}-${f.id}'),
            enabled: widget.enabled,
            maxLength: limit,
            minLines: paragraph ? 3 : 1,
            maxLines: paragraph ? 6 : 1,
            decoration: InputDecoration(
              counterText: '',
              hintText: f.required ? '请填写' : '选填',
            ),
            onChanged: (value) => _text[f.id] = value,
            validator: (value) {
              final text = value?.trim() ?? '';
              if (f.required && text.isEmpty) return '请填写这一项';
              if (text.runes.length > limit) return '最多 $limit 个字符';
              return null;
            },
          )
        else
          Wrap(
            spacing: 9,
            runSpacing: 6,
            children: [
              for (var i = 1; i <= f.options.length; i++)
                FilterChip(
                  key: ValueKey('agent-choice-${f.id}-$i'),
                  label: Text(f.options[i - 1]),
                  selected: selection.contains(i),
                  onSelected: widget.enabled
                      ? (value) => setState(() {
                          if (!multiple) selection.clear();
                          if (value) {
                            selection.add(i);
                          } else {
                            selection.remove(i);
                          }
                          _error = null;
                        })
                      : null,
                ),
            ],
          ),
        if (multiple) Text('可选择多项', style: type(12, color: subtle)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.surface;
    if (!_supported) {
      return Text('当前版本无法显示这份交互，请更新客户端。', style: type(14, color: amber));
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border.all(color: const Color(0xffd9e4da)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Label('成员提问', dot: true),
              ),
              const SizedBox(height: 12),
              Text(
                spec.title,
                style: type(20, weight: FontWeight.w700, height: 1.35),
              ),
              if (spec.description.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  spec.description,
                  style: type(14, color: subtle, height: 1.55),
                ),
              ],
              for (final field in spec.fields)
                Padding(
                  key: ValueKey('field-${spec.id}-${field.id}'),
                  padding: const EdgeInsets.only(top: 18),
                  child: _field(field),
                ),
              const SizedBox(height: 18),
              Divider(),
              const SizedBox(height: 12),
              Text('只提交回答，不授予权限。请勿填写密码或密钥。', style: type(12, color: subtle)),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: type(13, color: danger)),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  for (var i = 1; i <= spec.actions.length; i++)
                    if (i == 1)
                      FilledButton(
                        onPressed: widget.enabled ? () => _submit(i) : null,
                        child: Text(spec.actions.first),
                      )
                    else
                      OutlinedButton(
                        onPressed: widget.enabled ? () => _submit(i) : null,
                        child: Text(spec.actions[i - 1]),
                      ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Protocol option IDs start at one. The pending review and the final
/// receipt must display the same values as the Harness.
String agentAnswerText(UiField f, UiAnswer a) => switch (a.whichValue()) {
  UiAnswer_Value.text => a.text,
  UiAnswer_Value.checked => a.checked ? '是' : '否',
  UiAnswer_Value.selection =>
    a.selection.indices
        .where((i) => i > 0 && i <= f.options.length)
        .map((i) => f.options[i - 1])
        .join('、'),
  _ => '',
};

/// Read-only receipt. Never reconstruct a live form from submitted values.
class AgentReceipt extends StatelessWidget {
  const AgentReceipt({super.key, required this.surface, required this.event});
  final UiSurface surface;
  final UiEvent event;

  @override
  Widget build(BuildContext context) {
    if (surface.id != event.surfaceId ||
        event.action < 1 ||
        event.action > surface.actions.length) {
      return const SizedBox.shrink();
    }
    final lines = <String>[];
    for (final a in event.answers) {
      final f = surface.fields.where((f) => f.id == a.fieldId).firstOrNull;
      if (f == null) continue;
      final value = agentAnswerText(f, a);
      lines.add('${f.label}　$value');
    }
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      shape: const Border(),
      collapsedShape: const Border(),
      title: Text(
        '已回复 · ${surface.actions[event.action - 1]}',
        style: type(14, color: accent, weight: FontWeight.w600),
      ),
      childrenPadding: const EdgeInsets.only(bottom: 12),
      children: [
        for (final text in [surface.title, ...lines])
          Align(
            alignment: Alignment.centerLeft,
            child: Text(text, style: type(14, height: 1.65, color: body)),
          ),
      ],
    );
  }
}
