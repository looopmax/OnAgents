import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'controller.dart';

Future<void> editGroupNote(
  BuildContext context,
  WorkspaceController state,
) async {
  final initial = state.groupMemory;
  if (initial == null) return;
  await panel<void>(context, '群共享记忆', _Edit(state, initial), width: 468);
}

class _Edit extends StatefulWidget {
  const _Edit(this.controller, this.initial);
  final WorkspaceController controller;
  final GroupMemory initial;
  @override
  State<_Edit> createState() => _EditState();
}

class _EditState extends State<_Edit> {
  late final text = TextEditingController(text: widget.initial.text);
  late final String thread;
  late final String title;
  bool busy = false;
  String? message;

  @override
  void initState() {
    super.initState();
    // Bind the dialog to the group it opened for, even during a reconnect.
    thread = widget.controller.selected;
    title = widget.controller.group!.name;
  }

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> _submit({bool revoke = false}) async {
    if (busy) return;
    final value = revoke ? '' : text.text.trim();
    if (!revoke && (value.isEmpty || value.runes.length > 360)) {
      setState(() => message = '请输入 1 至 360 个字符。');
      return;
    }
    setState(() => busy = true);
    if (revoke &&
        !await confirm(
          context,
          '撤销群共享记忆？',
          '未批准的引用会失效。已发送的内容和历史消息无法撤回。',
          '撤销共享',
        )) {
      if (mounted) setState(() => busy = false);
      return;
    }
    if (!mounted) return;
    final ok = await widget.controller.saveGroupMemory(
      thread,
      widget.initial,
      value,
    );
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        busy = false;
        message = widget.controller.error.isEmpty
            ? '暂时无法保存，请重新打开。'
            : widget.controller.error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked =
        widget.controller.goalActive || !widget.controller.canEditGroup;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('「$title」的当前成员', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        const Text('内容保存在本机。提交群目标时勾选并审核后，才会提供给本群成员及其模型。群版本变化后需重新设置。'),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('group-note-text'),
          controller: text,
          readOnly: busy || locked,
          minLines: 3,
          maxLines: 7,
          maxLength: 360,
          decoration: const InputDecoration(
            labelText: '协作时要记住的内容',
            alignLabelWithHint: true,
          ),
        ),
        if (locked) const Text('群目标执行期间或设备离线时暂时只读。'),
        if (message != null) Semantics(liveRegion: true, child: Text(message!)),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            if (widget.initial.text.isNotEmpty)
              TextButton(
                onPressed: busy || locked ? null : () => _submit(revoke: true),
                child: const Text('撤销共享'),
              ),
            FilledButton(
              key: const ValueKey('save-group-note'),
              onPressed: busy || locked ? null : () => _submit(),
              child: const Text('保存到本群'),
            ),
          ],
        ),
      ],
    );
  }
}
