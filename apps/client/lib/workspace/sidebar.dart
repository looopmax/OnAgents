import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import '../settings/remote_sessions_page.dart';
import 'controller.dart';

class WorkspaceSidebar extends StatefulWidget {
  const WorkspaceSidebar({
    super.key,
    required this.state,
    required this.select,
    required this.createAgent,
    required this.createGroup,
    required this.openSettings,
    required this.openAccount,
    required this.devices,
    required this.openRemote,
    required this.remote,
    required this.history,
    required this.inbox,
    required this.onRemoteDevice,
  });
  final WorkspaceController state;
  final ValueChanged<String> select;
  final ValueChanged<AgentCard> openRemote;
  final ValueChanged<LinkedHost> onRemoteDevice;
  final AgentCard? remote;
  final VoidCallback createAgent,
      createGroup,
      openSettings,
      openAccount,
      devices,
      history,
      inbox;
  @override
  State<WorkspaceSidebar> createState() => _SidebarState();
}

class _SidebarState extends State<WorkspaceSidebar> {
  final collapsed = <String>{};
  WorkspaceController get state => widget.state;

  Widget _heading(String title, String action, VoidCallback? add) => Padding(
    padding: const EdgeInsets.fromLTRB(13, 4, 2, 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: type(17, color: navText, weight: FontWeight.w700),
          ),
        ),
        IconButton(
          tooltip: action,
          onPressed: add,
          icon: const Icon(LucideIcons.plus, color: navText, size: 18),
        ),
      ],
    ),
  );

  Widget _item({
    required String label,
    required Widget icon,
    required bool selected,
    required VoidCallback onTap,
    String? id,
    bool dim = false,
    Key? key,
  }) {
    final count = state.prefs.hideBadges ? 0 : state.book.unread[id] ?? 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected ? const Color(0xffe0f2de) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          key: key,
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          hoverColor: selected ? null : const Color(0x14ffffff),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 11,
              vertical: state.prefs.compact ? 4 : 8,
            ),
            child: Row(
              children: [
                Opacity(opacity: dim ? .55 : 1, child: icon),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type(
                      15,
                      weight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected
                          ? sidebar
                          : dim
                          ? navSecondary
                          : navText,
                    ),
                  ),
                ),
                if (count > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: gold,
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: Text(
                      count > 99 ? '99+' : '$count',
                      style: type(11, weight: FontWeight.bold),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _accountAgent(AccountDevice device, AccountAgent agent) => _item(
    key: ValueKey('account-agent-${agent.id}'),
    label: agent.name,
    icon: Stack(
      clipBehavior: Clip.none,
      children: [
        Avatar(agent.avatar, size: 28),
        Positioned(
          right: -4,
          bottom: -3,
          child: Tooltip(
            message: '同账号目录',
            child: Container(
              decoration: const BoxDecoration(
                color: sidebar,
                shape: BoxShape.circle,
              ),
              padding: const EdgeInsets.all(2),
              child: Icon(LucideIcons.cloud, size: 11, color: navSecondary),
            ),
          ),
        ),
      ],
    ),
    selected: false,
    dim: !device.online,
    onTap: () => _showAccountAgent(device, agent),
  );

  Future<void> _showAccountAgent(AccountDevice device, AccountAgent agent) =>
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Row(
            children: [
              Avatar(agent.avatar, size: 30),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  agent.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('来源设备：${device.name.isEmpty ? '其他设备' : device.name}'),
              const SizedBox(height: 8),
              Text('状态：${device.online ? '在线' : '离线'}'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
          ],
        ),
      );

  Widget _device(
    LinkedHost? peer,
    List<AgentCard> cards, {
    AccountDevice? account,
    List<AccountAgent> accountAgents = const [],
  }) {
    final local = peer == null && account == null;
    final id = peer?.hostId ?? account?.hostId ?? 'local';
    final name = peer?.name ?? account?.name ?? state.device;
    final online = local
        ? state.session.online
        : peer != null
        ? state.session.online && peer.online
        : account?.online ?? false;
    final connection = online
        ? '在线'
        : local && state.session.connecting
        ? '连接中'
        : local && state.session.stopped
        ? '已停止'
        : '离线';
    final status = online ? const Color(0xff98dfb5) : const Color(0xffb8c9c6);
    final open = !collapsed.contains(id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox.square(
                dimension: 27,
                child: IconButton(
                  tooltip: open ? '收起$name' : '展开$name',
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    open ? LucideIcons.chevronDown : LucideIcons.chevronRight,
                    size: 15,
                    color: navSecondary,
                  ),
                  onPressed: () => setState(() {
                    if (open) {
                      collapsed.add(id);
                    } else {
                      collapsed.remove(id);
                    }
                  }),
                ),
              ),
              Expanded(
                child: InkWell(
                  key: local ? const ValueKey('devices') : ValueKey('host-$id'),
                  onTap: local
                      ? widget.devices
                      : peer == null
                      ? null
                      : () => widget.onRemoteDevice(peer),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    child: Row(
                      children: [
                        Icon(
                          switch (peer?.platform ??
                              account?.platform ??
                              state.session.view?.device.platform) {
                            'Android' ||
                            'iOS' ||
                            'HarmonyOS' => LucideIcons.smartphone,
                            _ =>
                              local ? LucideIcons.laptop : LucideIcons.monitor,
                          },
                          color: navSecondary,
                          size: 17,
                        ),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Tooltip(
                            message: name,
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: type(
                                14,
                                color: Colors.white,
                                weight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                        if (account != null) ...[
                          const SizedBox(width: 5),
                          Tooltip(
                            message: '同账号设备',
                            child: Icon(
                              LucideIcons.cloud,
                              size: 13,
                              color: navSecondary,
                            ),
                          ),
                        ],
                        if (local) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0x1affffff),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text('本机', style: type(10, color: navText)),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              online
                  ? Dot(status, size: 7)
                  : Icon(LucideIcons.circle, size: 9, color: status),
              const SizedBox(width: 5),
              Text(connection, style: type(12, color: status)),
              if (local)
                SizedBox.square(
                  dimension: 28,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    tooltip: '在本机添加智能体',
                    onPressed: state.ready ? widget.createAgent : null,
                    icon: const Icon(
                      LucideIcons.plus,
                      size: 15,
                      color: navSecondary,
                    ),
                  ),
                )
              else
                const SizedBox(width: 10),
            ],
          ),
          if (open)
            Container(
              margin: const EdgeInsets.only(left: 13),
              padding: const EdgeInsets.only(left: 12),
              decoration: const BoxDecoration(
                border: Border(left: BorderSide(color: Color(0x30ffffff))),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final agent in accountAgents)
                    _accountAgent(account!, agent),
                  if (local)
                    for (final agent in state.book.agents)
                      _item(
                        key: ValueKey('agent-${agent.id}'),
                        label: agent.member.name,
                        id: 'agent/${agent.id}',
                        icon: Avatar(agent.member.avatar, size: 28),
                        selected:
                            widget.remote == null &&
                            state.selected == 'agent/${agent.id}',
                        onTap: () => widget.select('agent/${agent.id}'),
                      )
                  else
                    for (final card in cards)
                      _item(
                        label: card.name,
                        icon: Avatar(card.avatar, size: 28),
                        selected: widget.remote?.address == card.address,
                        dim: !online,
                        onTap: () => widget.openRemote(card),
                      ),
                  if (local
                      ? state.book.agents.isEmpty
                      : accountAgents.isEmpty && cards.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(11, 6, 0, 7),
                      child: Text(
                        local
                            ? '还没有智能体'
                            : online
                            ? '未开放智能体'
                            : '暂无可用智能体',
                        style: type(13, color: navSecondary),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hosts = state.session.view?.hosts;
    final hub = hosts?.collaboration;
    final accountsByHost = <String, AccountDevice>{};
    final agentsByHost = <String, List<AccountAgent>>{};
    final agentIdsByHost = <String, Set<String>>{};
    for (final device in state.accountDevices) {
      if (device.hostId.isEmpty) continue;
      accountsByHost.putIfAbsent(device.hostId, () => device);
      final agents = agentsByHost.putIfAbsent(device.hostId, () => []);
      final ids = agentIdsByHost.putIfAbsent(device.hostId, () => <String>{});
      for (final agent in device.agents) {
        if (agent.id.isNotEmpty && ids.add(agent.id)) agents.add(agent);
      }
    }
    final pairedHosts = <String>{};
    return Material(
      color: sidebar,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 22, 18, 21),
              child: Row(
                children: [
                  const Brand(size: 32, onDark: true),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'OnAgents',
                      style: type(
                        22,
                        color: Colors.white,
                        weight: FontWeight.w700,
                      ).copyWith(letterSpacing: -.7),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 13),
                children: [
                  _heading(
                    'Agents',
                    '添加智能体',
                    state.ready ? widget.createAgent : null,
                  ),
                  _device(null, []),
                  for (final peer in hosts?.peers ?? <LinkedHost>[])
                    if (pairedHosts.add(peer.hostId))
                      _device(
                        peer,
                        hub?.peers
                                .where((a) => a.hostId == peer.hostId)
                                .toList() ??
                            const <AgentCard>[],
                        account: accountsByHost[peer.hostId],
                        accountAgents:
                            agentsByHost[peer.hostId] ?? const <AccountAgent>[],
                      ),
                  for (final entry in accountsByHost.entries)
                    if (pairedHosts.add(entry.key))
                      _device(
                        null,
                        const <AgentCard>[],
                        account: entry.value,
                        accountAgents:
                            agentsByHost[entry.key] ?? const <AccountAgent>[],
                      ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(12, 8, 8, 9),
                    child: Divider(color: Color(0x2bffffff)),
                  ),
                  _heading(
                    'Groups',
                    '创建群组',
                    state.ready ? widget.createGroup : null,
                  ),
                  for (final group in state.book.groups)
                    _item(
                      key: ValueKey('group-${group.id}'),
                      label: group.name,
                      id: 'group/${group.id}',
                      icon: GroupIcon(
                        ['ideas', 'reading', 'weekly'][group.id.codeUnitAt(0) %
                            3],
                        size: 27,
                      ),
                      selected:
                          widget.remote == null &&
                          state.selected == 'group/${group.id}',
                      onTap: () => widget.select('group/${group.id}'),
                    ),
                  if (state.book.groups.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 4, 0, 15),
                      child: Text(
                        '还没有群组',
                        style: type(13, color: navSecondary),
                      ),
                    ),
                ],
              ),
            ),
            if (hub != null &&
                hosts!.hasCollaboration() &&
                (hosts.peers.isNotEmpty || hub.entries.isNotEmpty))
              _entry(
                const ValueKey('collaboration'),
                LucideIcons.messagesSquare,
                '跨设备协作',
                widget.inbox,
              ),
            _entry(
              const ValueKey('history'),
              LucideIcons.history,
              '任务与记录',
              widget.history,
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(15, 8, 15, 0),
              child: Divider(color: Color(0x33ffffff)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(15, 11, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: widget.openAccount,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.all(7),
                        child: Row(
                          children: [
                            const Avatar(5, size: 28),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                state.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type(14, color: navText),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('remote-sessions-entry'),
                    tooltip: '跨设备会话',
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const RemoteSessionsPage(),
                      ),
                    ),
                    icon: const Icon(
                      LucideIcons.cloud,
                      size: 18,
                      color: navText,
                    ),
                    constraints: const BoxConstraints.tightFor(
                      width: 34,
                      height: 34,
                    ),
                    padding: EdgeInsets.zero,
                  ),
                  const SizedBox(width: 4),
                  Container(
                    width: 1,
                    height: 20,
                    color: const Color(0x33ffffff),
                  ),
                  const SizedBox(width: 6),
                  TextButton.icon(
                    key: const ValueKey('settings'),
                    onPressed: widget.openSettings,
                    style: TextButton.styleFrom(foregroundColor: navText),
                    icon: const Icon(
                      LucideIcons.settings,
                      size: 18,
                      color: navText,
                    ),
                    label: const Text('设置'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _entry(Key key, IconData icon, String title, VoidCallback action) =>
      InkWell(
        key: key,
        onTap: action,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 17, color: navSecondary),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  title,
                  style: type(13, color: navText),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      );
}
