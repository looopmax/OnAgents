import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'controller.dart';
import 'pane_layout.dart';
import 'group_activity.dart';
import 'group_transfer.dart';

/// The same group can contain several Agents on a single Host. Group by
/// device IDs, even if two devices and all their Agents have identical names.
class GroupMembers extends StatefulWidget {
  const GroupMembers({super.key, required this.state, required this.close});
  final WorkspaceController state;
  final VoidCallback close;

  @override
  State<GroupMembers> createState() => _GroupMembersState();
}

class _GroupMembersState extends State<GroupMembers> {
  WorkspaceController get state => widget.state;
  Timer? _expiry;

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  void _scheduleRefresh(GroupActivity activity) {
    // When no new snapshot arrives, the last displayed one must still expire.
    // Only schedule a local repaint at the nearest actual deadline.
    _expiry?.cancel();
    final next = activity.nextExpiry;
    if (next == null) return;
    _expiry = Timer(
      DateTime.fromMillisecondsSinceEpoch(
        next * 1000,
      ).difference(DateTime.now()),
      () {
        if (mounted) setState(() {});
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final activity = GroupActivity(state);
    final group = activity.group;
    _scheduleRefresh(activity);
    final hosts = <String, List<String>>{};
    for (final id in group.agentIds) {
      hosts.putIfAbsent(activity.deviceId(id), () => []).add(id);
    }
    final home = activity.shared ? group.homeDeviceId : state.localDeviceId;
    // A mobile controller can own the group without owning an Agent.
    final order = {home, ...hosts.keys, ...group.controllers};
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: line)),
        ),
        child: SafeArea(
          child: Column(
            children: [
              InspectorHeader(
                '群成员 · ${group.agentIds.length}',
                widget.close,
                tooltip: '关闭成员栏',
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    if (group.archived || activity.homeUnavailable)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Text(
                          group.archived
                              ? '群组已归档，不能继续发言。'
                              : state.groupPauseReason,
                          style: type(13, color: amber, height: 1.6),
                        ),
                      ),
                    for (final host in order) ...[
                      if (host != home) Divider(height: 24, color: line),
                      _device(activity, host, home == host),
                      const SizedBox(height: 8),
                      if (hosts[host] == null)
                        Text(
                          host == home ? '仅负责群消息排序和调度' : '仅参与群聊和验收',
                          style: type(13, color: subtle),
                        )
                      else
                        for (final id in hosts[host]!) _member(activity, id),
                    ],
                    GroupTransferControl(state: state),
                    const SizedBox(height: 20),
                    Text(
                      group.archived ? '这里只保留归档时的成员记录。' : '状态仅反映这个群里的回复和分工。',
                      style: type(12, color: muted, height: 1.6),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _device(GroupActivity activity, String host, bool home) {
    final local = host == state.localDeviceId;
    final account = activity.device(host);
    final label = local ? state.device : state.accountDeviceLabel(account);
    final platform = local
        ? state.session.view?.device.platform
        : account?.platform;
    final mobile = const {'ios', 'android'}.contains(platform?.toLowerCase());
    return Semantics(
      key: ValueKey('group-host-$host'),
      header: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(
              mobile ? LucideIcons.smartphone : LucideIcons.laptop,
              size: 16,
              color: forest,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Tooltip(
                    message: label,
                    child: Text(
                      label,
                      style: type(14, weight: FontWeight.w600, color: forest),
                    ),
                  ),
                  if (local || (home && activity.shared))
                    Text(
                      [
                        if (local) '本机',
                        if (home && activity.shared) '调度设备',
                      ].join(' · '),
                      style: type(12, color: subtle),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _member(GroupActivity activity, String id) {
    final agent = state.findAgent(id);
    final status = activity.member(id);
    final color = switch (status.phase) {
      MemberPhase.busy => teal,
      MemberPhase.waiting || MemberPhase.assisting => amber,
      MemberPhase.idle => accent,
      _ => muted,
    };
    final lead = id == activity.group.lead;
    final subtext = [
      if (lead) '负责人',
      if (status.detail.isNotEmpty) status.detail,
    ].join(' · ');
    final name = agent?.member.name ?? '成员不可用';
    return Padding(
      key: ValueKey('group-member-$id'),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Avatar(agent?.member.avatar ?? 0, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Tooltip(
                  message: name,
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type(15, weight: FontWeight.w600),
                  ),
                ),
                if (subtext.isNotEmpty)
                  Text(
                    subtext,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type(12, color: subtle, height: 1.6),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            switch (status.phase) {
              MemberPhase.idle => Icons.circle_outlined,
              MemberPhase.sleeping => LucideIcons.moon,
              MemberPhase.busy => LucideIcons.activity,
              MemberPhase.assisting || MemberPhase.waiting => LucideIcons.clock,
              _ => Icons.circle,
            },
            size:
                status.phase == MemberPhase.busy ||
                    status.phase == MemberPhase.waiting ||
                    status.phase == MemberPhase.assisting ||
                    status.phase == MemberPhase.sleeping
                ? 14
                : 8,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            status.phase.label,
            style: type(13, weight: FontWeight.w500, color: color),
          ),
        ],
      ),
    );
  }
}
