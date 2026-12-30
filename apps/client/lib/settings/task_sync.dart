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
        '在设备间同步新任务？',
        Builder(
          builder: (context) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '「${state.device}」只与同一账号下也开启同步的桌面设备共享新任务。对方能看到目标、已验收答复和进度，也能请求接续。',
                style: type(14, height: 1.6),
              ),
              const SizedBox(height: 14),
              Text(
                '双方在线时端到端加密传送，离线只在发送设备排队。服务器不保存任务。请留意目标和答复中引用的私人内容，调用外部模型时仍会发送推理所需内容。',
                style: type(14, height: 1.6),
              ),
              const SizedBox(height: 14),
              Text(
                '旧任务、未验收草稿、文件授权和会话记忆留在本机。关闭会取消待发任务，已经接收的记录和旧版云端副本会保留。',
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
    if (policy == null || !policy.deviceOnly) {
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
              ? '双方在线时加密传送给同样开启同步的桌面设备。离线只在发送设备排队。'
              : '已关闭。开启后仅在设备间同步新任务，旧任务不会补发。设备发现和加密聊天不受影响。',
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
                ? '关闭同步后，可核对并删除旧版本从这台设备上传的任务记录。'
                : '仅核对旧版本从这台设备上传的记录。未主动删除的副本会保留。',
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
