import 'package:flutter/material.dart' hide Step;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

/// A preference for the next invocation. It never grants access to a file.
class InputPreference extends StatelessWidget {
  const InputPreference({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile.adaptive(
    value: value,
    contentPadding: EdgeInsets.zero,
    title: Text('让 AI 先提问', style: type(14, weight: FontWeight.w600)),
    subtitle: Text(
      '由成员设计问题和选项，等你回复后再执行。会额外调用一次模型。',
      style: type(12, color: subtle, height: 1.5),
    ),
    onChanged: onChanged,
  );
}

class NextTurn extends StatefulWidget {
  const NextTurn({super.key, required this.cancelled, required this.onSubmit});
  final bool cancelled;
  final void Function(String text, bool requestInput)? onSubmit;

  @override
  State<NextTurn> createState() => _NextTurnState();
}

class _NextTurnState extends State<NextTurn> {
  final input = TextEditingController();
  bool ask = false;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final submit = widget.onSubmit;
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('继续对话', style: type(16, weight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(
            widget.cancelled
                ? '从上一次已验收内容继续，跳过已取消的这一轮。'
                : '沿用这次会话的成员和已验收内容。开始独立对话请点「新任务」。',
            style: type(13, color: subtle, height: 1.5),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: input,
            minLines: 2,
            maxLines: 6,
            maxLength: 1500,
            decoration: const InputDecoration(
              hintText: '接下来想做什么？',
              counterText: '',
            ),
          ),
          InputPreference(
            value: ask,
            onChanged: (v) => setState(() => ask = v),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: ValueListenableBuilder(
              valueListenable: input,
              builder: (context, value, _) => FilledButton.icon(
                onPressed: submit == null || value.text.trim().isEmpty
                    ? null
                    : () => submit(value.text.trim(), ask),
                icon: const Icon(LucideIcons.arrowUp, size: 17),
                label: const Text('发送'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SessionInfo extends StatelessWidget {
  const SessionInfo(this.view, {super.key});
  final SessionView view;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: Text(
      [
        '会话 #${view.id}',
        '${view.acceptedTurns} 轮已验收',
        if (view.compactedTurns > 0) '${view.compactedTurns} 轮已压缩为节选，完整记录仍保留',
      ].join(' · '),
      style: type(13, color: subtle, height: 1.5),
    ),
  );
}
