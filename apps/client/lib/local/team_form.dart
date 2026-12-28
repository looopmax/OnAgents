import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'prompts.dart';

/// Opens the configuration form for a self-contained local three-person team.
Future<Team?> teamForm(
  BuildContext context, {
  required Member editor,
  Team? current,
  Set<String> takenNames = const {},
}) {
  return showDialog<Team>(
    context: context,
    builder: (_) =>
        _TeamDialog(editor: editor, current: current, takenNames: takenNames),
  );
}

class _TeamDialog extends StatefulWidget {
  const _TeamDialog({
    required this.editor,
    this.current,
    required this.takenNames,
  });
  final Member editor;
  final Team? current;
  final Set<String> takenNames;

  @override
  State<_TeamDialog> createState() => _TeamDialogState();
}

class _TeamDialogState extends State<_TeamDialog> {
  late final initial =
      widget.current?.deepCopy() ?? newLocalTeam(widget.editor);
  late final name = TextEditingController(text: _suggestName());

  String _suggestName() {
    if (widget.current != null) return initial.name;
    var candidate = initial.name;
    for (var n = 2; widget.takenNames.contains(candidate); n++) {
      candidate = '${initial.name} $n';
    }
    return candidate;
  }

  late final profiles = [initial.editor, initial.researcher, initial.reviewer];
  late final names = profiles
      .map((m) => TextEditingController(text: m.name))
      .toList();
  late final instructions = profiles
      .map((m) => TextEditingController(text: m.instructions))
      .toList();

  @override
  void dispose() {
    name.dispose();
    for (final c in [...names, ...instructions]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.current;
    final cleanTeamName = name.text.trim();
    final cleanNames = names.map((c) => c.text.trim()).toList();
    final unique = cleanNames.toSet().length == 3;
    String? nameError(String value) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return '请填写名称';
      if (trimmed.runes.length > 24) return '最多 24 个字符';
      return null;
    }

    String? instructionError(String value) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return '请填写职责';
      if (trimmed.runes.length > 400) return '最多 400 个字符';
      return null;
    }

    final teamError =
        nameError(cleanTeamName) ??
        (widget.takenNames.contains(cleanTeamName) ? '这个小组名已被使用' : null);
    final valid =
        teamError == null &&
        cleanNames.every((value) => nameError(value) == null) &&
        unique &&
        instructions.every((c) => instructionError(c.text) == null);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 640,
          maxHeight: MediaQuery.sizeOf(context).height - 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.max,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      current == null ? '创建本机小组' : '编辑本机小组',
                      style: type(20, weight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FormBlock(
                      '小组名称',
                      TextField(
                        controller: name,
                        maxLength: 24,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          counterText: '',
                          errorText: teamError,
                        ),
                      ),
                    ),
                    Text(
                      '角色设置只对这个小组生效。只有资料员能读取获准的原件，审校和编辑通过摘录和问答协作。',
                      style: type(13, color: subtle),
                    ),
                    if (current != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        '如有未结束任务，请先处理完再调整小组配置。修改已开放的成员会使其未完成的跨设备协作失效。',
                        style: type(13, color: amber),
                      ),
                    ],
                    const SizedBox(height: 16),
                    for (var i = 0; i < 3; i++) ...[
                      _RoleFields(
                        title: const ['编辑', '资料员', '审校'][i],
                        memberName: names[i],
                        instruction: instructions[i],
                        avatar: profiles[i].avatar,
                        nameError:
                            nameError(names[i].text) ??
                            (!unique ? '三个角色名字需各不相同' : null),
                        instructionError: instructionError(
                          instructions[i].text,
                        ),
                        onChanged: () => setState(() {}),
                        onAvatar: (value) =>
                            setState(() => profiles[i].avatar = value),
                      ),
                    ],
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 20, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: valid
                        ? () {
                            final result = Team(
                              id: current?.id ?? 0,
                              revision: current?.revision ?? 0,
                              name: cleanTeamName,
                              editor: _member(
                                names[0],
                                instructions[0],
                                profiles[0].avatar,
                              ),
                              researcher: _member(
                                names[1],
                                instructions[1],
                                profiles[1].avatar,
                              ),
                              reviewer: _member(
                                names[2],
                                instructions[2],
                                profiles[2].avatar,
                              ),
                            );
                            Navigator.pop(context, result);
                          }
                        : null,
                    child: const Text('保存配置'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Member _member(
  TextEditingController name,
  TextEditingController instructions,
  int avatar,
) => Member(
  name: name.text.trim(),
  instructions: instructions.text.trim(),
  avatar: avatar,
);

class _RoleFields extends StatelessWidget {
  const _RoleFields({
    required this.title,
    required this.memberName,
    required this.instruction,
    required this.avatar,
    required this.nameError,
    required this.instructionError,
    required this.onChanged,
    required this.onAvatar,
  });
  final String title;
  final TextEditingController memberName;
  final TextEditingController instruction;
  final int avatar;
  final String? nameError;
  final String? instructionError;
  final VoidCallback onChanged;
  final ValueChanged<int> onAvatar;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: type(14, weight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (var i = 0; i < 5; i++)
                  Semantics(
                    button: true,
                    selected: avatar == i,
                    label: '头像 ${i + 1}',
                    child: InkWell(
                      onTap: () => onAvatar(i),
                      customBorder: const CircleBorder(),
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: avatar == i ? accent : Colors.transparent,
                            width: 2,
                          ),
                        ),
                        child: Avatar(i, size: 34),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: memberName,
              maxLength: 24,
              onChanged: (_) => onChanged(),
              decoration: InputDecoration(
                labelText: '名字',
                counterText: '',
                errorText: nameError,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: instruction,
              maxLength: 400,
              minLines: 2,
              maxLines: 4,
              onChanged: (_) => onChanged(),
              decoration: InputDecoration(
                labelText: '职责',
                counterText: '',
                errorText: instructionError,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
