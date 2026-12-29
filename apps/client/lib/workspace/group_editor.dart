import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'controller.dart';

Future<bool> editGroup(
  BuildContext context,
  WorkspaceController state, {
  ChatGroup? group,
  ChatAgent? initial,
}) async =>
    await panel<bool>(
      context,
      group == null ? '创建群组' : '群组设置',
      _GroupEditor(state, group, initial),
      width: 480,
    ) ??
    false;

class _GroupEditor extends StatefulWidget {
  const _GroupEditor(this.state, this.group, this.initial);
  final WorkspaceController state;
  final ChatGroup? group;
  final ChatAgent? initial;

  @override
  State<_GroupEditor> createState() => _GroupEditorState();
}

class _GroupEditorState extends State<_GroupEditor> {
  late final name = TextEditingController(text: widget.group?.name);
  late final id = widget.group?.id ?? widget.state.client.newId();
  late final people = <String>{
    ...?widget.group?.agentIds,
    if (widget.group == null && widget.initial != null) widget.initial!.id,
  };
  late String? lead = widget.group?.lead ?? widget.initial?.id;
  String? error;
  bool busy = false;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (people.isEmpty || lead == null || name.text.trim().isEmpty) {
      setState(() => error = '请填写群名并选择至少一位智能体。');
      return;
    }
    setState(() => busy = true);
    final ok = await widget.state.saveGroup(
      ChatGroup(
        id: id,
        revision: widget.group?.revision ?? 0,
        name: name.text.trim(),
        agentIds: people,
        lead: lead,
      ),
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        error = widget.state.error;
        busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FormBlock(
        '群组名称',
        TextField(
          controller: name,
          maxLength: 32,
          decoration: const InputDecoration(
            hintText: '为这个群取个名字',
            counterText: '',
          ),
        ),
      ),
      Text('本机成员', style: type(14, weight: FontWeight.w600)),
      const SizedBox(height: 6),
      for (final agent in widget.state.book.agents)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.trailing,
          value: people.contains(agent.id),
          secondary: Avatar(agent.member.avatar, size: 35),
          title: Text(agent.member.name, style: type(15)),
          subtitle: Text(agent.role, style: type(12, color: subtle)),
          onChanged: busy
              ? null
              : (checked) => setState(() {
                  if (checked == true) {
                    people.add(agent.id);
                    lead ??= agent.id;
                  } else {
                    people.remove(agent.id);
                    if (lead == agent.id) lead = people.firstOrNull;
                  }
                }),
        ),
      if (people.isNotEmpty) ...[
        const SizedBox(height: 14),
        FormBlock(
          '群组负责人',
          DropdownButtonFormField<String>(
            key: ValueKey(lead),
            initialValue: lead,
            isExpanded: true,
            items: [
              for (final id in people)
                DropdownMenuItem(
                  value: id,
                  child: Text(widget.state.findAgent(id)?.member.name ?? ''),
                ),
            ],
            onChanged: busy ? null : (v) => setState(() => lead = v),
          ),
        ),
      ],
      Text(
        '群消息仅保存在本机。指定成员回复时，它能看到群内近期消息，看不到你的私聊。',
        style: type(13, color: subtle, height: 1.65),
      ),
      if (error != null) Text(error!, style: type(13, color: danger)),
      const SizedBox(height: 18),
      Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: busy ? null : _save,
            child: Text(widget.group == null ? '创建' : '保存'),
          ),
        ],
      ),
    ],
  );
}
