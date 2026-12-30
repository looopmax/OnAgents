import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'controller.dart';

/// Voluntary handoff only. A missed heartbeat never creates a new authority.
class GroupTransferControl extends StatelessWidget {
  const GroupTransferControl({super.key, required this.state});
  final WorkspaceController state;

  @override
  Widget build(BuildContext context) {
    final current = state.transfer;
    if (current != null && !current.expired) {
      final name = state.accountDeviceLabel(
        state.accountDevices.where((d) => d.id == current.deviceId).firstOrNull,
      );
      return Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              current.committed ? '已转交给「$name」' : '准备转交给「$name」',
              style: type(14, weight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              '${current.committed ? "同步中" : "设备确认中"} · ${current.confirmed}/${current.devices}。请保持本机和接收设备在线。',
              style: type(13, color: muted, height: 1.5),
            ),
          ],
        ),
      );
    }
    if (!state.book.supportsGroupTransfer ||
        state.isGroupGuest ||
        state.group?.homeDeviceId.isEmpty != false ||
        state.group!.archived) {
      return const SizedBox.shrink();
    }
    final reason = state.transferBlocker;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 30, color: line),
        if (current?.expired == true)
          Text(
            '设备确认超时，仍由本机调度。请确保所有设备已更新并保持在线。',
            style: type(13, color: amber, height: 1.5),
          ),
        TextButton.icon(
          key: const ValueKey('show-transfer'),
          onPressed: !state.ready || reason.isNotEmpty
              ? null
              : () => panel<bool>(
                  context,
                  '转交群调度',
                  _SelectDevice(
                    state: state,
                    thread: state.selected,
                    revision: state.group!.revision,
                  ),
                  width: 480,
                ),
          icon: const Icon(LucideIcons.arrowRightLeft, size: 16),
          label: const Text('转交群调度'),
        ),
        if (reason.isNotEmpty)
          Text(reason, style: type(12, color: muted, height: 1.5)),
      ],
    );
  }
}

class _SelectDevice extends StatefulWidget {
  const _SelectDevice({
    required this.state,
    required this.thread,
    required this.revision,
  });
  final WorkspaceController state;
  final String thread;
  final int revision;

  @override
  State<_SelectDevice> createState() => _SelectDeviceState();
}

class _SelectDeviceState extends State<_SelectDevice> {
  String? target;
  bool submitting = false;
  String? error;

  Future<void> submit() async {
    if (target == null || submitting) return;
    setState(() => submitting = true);
    final state = widget.state;
    final ok = await state.transferGroup(
      widget.thread,
      widget.revision,
      target!,
    );
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        submitting = false;
        error = state.error.isNotEmpty ? state.error : '群组或设备状态已变化，请重新检查。';
      });
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.state,
    builder: (context, _) {
      final state = widget.state;
      final choices = state.transferCandidates;
      if (state.selected != widget.thread ||
          state.group?.revision != widget.revision ||
          state.isGroupGuest ||
          state.group?.archived == true) {
        return const Text('群组已变化，请重新打开成员栏。');
      }
      final blocked = state.transferBlocker;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '选择一台经常在线的设备，接收群消息、调整群成员并分派新目标。本机仍可参与群聊。',
            style: type(14, color: body, height: 1.6),
          ),
          const SizedBox(height: 14),
          for (final d in choices)
            ListTile(
              key: ValueKey('transfer-to-${d.id}'),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              selected: target == d.id,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              selectedTileColor: surface,
              leading: Icon(
                target == d.id ? LucideIcons.checkCircle2 : LucideIcons.circle,
                size: 18,
                color: target == d.id ? forest : subtle,
              ),
              title: Text(
                state.accountDeviceLabel(d),
                style: type(14, weight: FontWeight.w600),
              ),
              subtitle: d.platform.isEmpty
                  ? null
                  : Text(d.platform, style: type(12, color: subtle)),
              onTap: submitting ? null : () => setState(() => target = d.id),
            ),
          const SizedBox(height: 12),
          Text(
            '转交前请保持全部设备在线。90 秒内未收齐确认，本机继续调度。确认完成后本机会交出调度权，不能自动撤回。历史和草稿留在原设备，旧目标仅可查看。',
            style: type(13, color: muted, height: 1.6),
          ),
          if (blocked.isNotEmpty || error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                blocked.isNotEmpty ? blocked : error!,
                style: type(13, color: danger),
              ),
            ),
          const SizedBox(height: 18),
          FilledButton(
            key: const ValueKey('confirm-transfer'),
            onPressed:
                !state.ready ||
                    submitting ||
                    blocked.isNotEmpty ||
                    !choices.any((d) => d.id == target)
                ? null
                : submit,
            child: const Text('确认转交'),
          ),
        ],
      );
    },
  );
}
