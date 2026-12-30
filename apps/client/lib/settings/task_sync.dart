import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import '../workspace/controller.dart';
import 'rows.dart';
import 'task_copies.dart';

/// The switch belongs to the local execution Host. Receiving an encrypted
/// message, joining a group or signing into GitHub never grants this consent.
class TaskSyncSettings extends StatelessWidget {
  const TaskSyncSettings(this.state, {super.key});

  final WorkspaceController state;

  Future<void> _set(
    BuildContext context,
    TaskSyncPolicy displayed,
    bool enable,
  ) async {
    final choice = displayed.deepCopy();
    if (enable) {
      final accepted = await panel<bool>(
        context,
        '开启这台设备的任务同步？',
        Builder(
          builder: (context) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '仅适用于「${state.device}」上的当前账号。开启后新建任务的目标、已验收答复和事件信息会上传到账号服务。其他开启同步的桌面设备可查看并请求接续。',
                style: type(14, height: 1.6),
              ),
              const SizedBox(height: 14),
              Text(
                '账号服务能读取这些正文。目标或答复中引用的私人内容也会同步。旧任务、未验收草稿、文件授权和会话记忆留在本机。',
                style: type(14, height: 1.6),
              ),
              const SizedBox(height: 14),
              Text(
                '关闭后停止新的同步，已发出的请求可能完成。已有云端副本不会自动删除。',
                style: type(13, color: muted, height: 1.6),
              ),
              const SizedBox(height: 22),
              FilledButton(
                key: const ValueKey('confirm-task-sync'),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('仅同步新任务'),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('保持关闭'),
              ),
            ],
          ),
        ),
      );
      if (!context.mounted || accepted != true) return;
    }
    final changed = await state.setTaskSync(choice, enable);
    if (changed || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(state.error.isEmpty ? '请重新确认设备和同步设置。' : state.error),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final policy = state.book.hasTaskSync() ? state.book.taskSync : null;
    if (policy == null) {
      return SettingsRow(
        '任务同步',
        state.session.embedded
            ? '在执行任务的桌面设备上分别管理。此设备仍可参加私聊和群组。'
            : '当前服务没有提供同步开关。旧版桌面服务可能自动上传任务，请先升级并重启本机 Harness。',
        value: state.session.embedded ? '桌面端管理' : '暂不可用',
      );
    }
    final copies = state.book.hasTaskCopies() ? state.book.taskCopies : null;
    final blocked =
        copies != null && (copies.pending || copies.recheckRequired);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsRow(
          '同步本机新任务',
          policy.enabled
              ? '同账号设备可查看任务目标和已验收答复。关闭后不再同步，已有云端副本会保留。'
              : '已关闭。新任务保存在本机，开启后也不会补传旧会话。设备发现和加密聊天不受影响。',
          control: Switch(
            key: const ValueKey('task-sync'),
            value: policy.enabled,
            onChanged: state.ready && !blocked
                ? (enable) => _set(context, policy, enable)
                : null,
          ),
        ),
        if (copies != null) ...[
          const Divider(),
          SettingsRow(
            '云端任务副本',
            copies.pending
                ? '正在等待账号服务确认。'
                : copies.recheckRequired
                ? '上次删除结果未确认。请先查看副本，再开启同步。'
                : policy.enabled
                ? '关闭同步后，可核对并删除这台设备上传的任务记录。'
                : '查看这台设备上传的会话和事件数量。未主动删除的副本会保留。',
            control: TextButton(
              key: const ValueKey('check-task-copies'),
              onPressed: state.ready && !policy.enabled && !copies.pending
                  ? () => panel<void>(
                      context,
                      '云端任务副本',
                      TaskCopiesPanel(state, policy.deepCopy()),
                    )
                  : null,
              child: Text(copies.recheckRequired ? '重新核对' : '查看副本'),
            ),
          ),
        ],
      ],
    );
  }
}
