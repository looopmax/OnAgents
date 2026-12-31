import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';
import 'controller.dart';

class ResumeConflicts extends StatelessWidget {
  const ResumeConflicts(this.state, {super.key});
  final WorkspaceController state;
  String label(String kind) => switch (kind) {
    'draft' => '草稿',
    'selection' => '选中会话',
    _ => '阅读位置',
  };
  String device(String id) => id == state.localDeviceId
      ? '这台设备'
      : state.accountDevices.where((d) => d.id == id).firstOrNull?.name ??
            '同账号设备';
  String choiceText(String kind, String value) {
    if (kind != 'selection') return value.isEmpty ? '空草稿' : value;
    if (value.startsWith('group/')) {
      return state.book.groups
              .where((g) => 'group/${g.id}' == value)
              .firstOrNull
              ?.name ??
          '原群组';
    }
    final id = value.startsWith('agent/') ? value.substring(6) : value;
    final member = state.findAgent(id);
    return member == null
        ? '原会话'
        : '${member.member.name} · ${state.memberDeviceLabel(id)}';
  }

  Future<void> choose(BuildContext context, ResumeConflict conflict) async {
    final thread = state.selected;
    String? choice;
    final result = await panel<String>(
      context,
      '选择要保留的${label(conflict.kind)}',
      StatefulBuilder(
        builder: (context, setState) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final item in conflict.choices)
              ListTile(
                leading: Icon(
                  choice == item.version
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                title: Text(device(item.device)),
                subtitle: Text(choiceText(conflict.kind, item.value)),
                onTap: () => setState(() => choice = item.version),
              ),
            FilledButton(
              onPressed: choice == null
                  ? null
                  : () => Navigator.pop(context, choice),
              child: const Text('保留选中版本'),
            ),
          ],
        ),
      ),
      width: 500,
    );
    if (result != null && state.selected == thread) {
      await state.changeResume(
        ResumeEdit(
          operation: 'resolve',
          kind: conflict.kind,
          revision: conflict.revision,
          keep: result,
        ),
        thread: thread,
      );
      if (conflict.kind == 'selection') await state.restoreSelection();
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final conflict in state.book.chatResume.conflicts)
        TextButton.icon(
          icon: const Icon(Icons.compare_arrows),
          label: Text(
            '选择要保留的${label(conflict.kind)} · ${conflict.choices.length} 个版本',
          ),
          onPressed: state.ready ? () => choose(context, conflict) : null,
        ),
    ],
  );
}
