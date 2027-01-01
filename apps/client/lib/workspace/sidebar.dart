import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'chat_search.dart';
import 'controller.dart';
import 'pane_layout.dart';
import 'devices.dart';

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
    required this.onRemoteDevice,
  });
  final WorkspaceController state;
  final ValueChanged<String> select;
  final ValueChanged<AccountDevice?> onRemoteDevice;
  final VoidCallback createAgent,
      createGroup,
      openSettings,
      openAccount,
      devices;
  @override
  State<WorkspaceSidebar> createState() => _SidebarState();
}

class _SidebarState extends State<WorkspaceSidebar> {
  Color get _background => navigationCanvas;
  Color get _active => navigationSelection;
  Color get _muted => subtle;
  Color get _divider => ink.withValues(alpha: .12);
  Color get _green => forest;
  static const _radius = BorderRadius.all(Radius.circular(10));

  final collapsed = <String>{};
  final search = TextEditingController();
  WorkspaceController get state => widget.state;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> _searchHistory() async {
    final thread = await chatSearchPanel(context, state);
    if (mounted && thread != null && state.online) widget.select(thread);
  }

  Widget _search() {
    final touch = MediaQuery.sizeOf(context).width < 795;
    final extent = touch ? 44.0 : 36.0;
    final icons = BoxConstraints(minHeight: extent, minWidth: extent);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: TextField(
        key: const ValueKey('sidebar-filter'),
        controller: search,
        onChanged: (_) => setState(() {}),
        style: type(14, color: ink),
        decoration: InputDecoration(
          filled: true,
          fillColor: Theme.of(context).colorScheme.surface,
          hintText: '搜索会话',
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
          prefixIconConstraints: icons,
          suffixIconConstraints: icons,
          prefixIcon: state.book.supportsSearch
              ? _button(
                  LucideIcons.search,
                  '搜索聊天记录',
                  state.online ? _searchHistory : null,
                  key: const ValueKey('open-chat-search'),
                  size: 16,
                )
              : Icon(LucideIcons.search, size: 16, color: _muted),
          suffixIcon: search.text.isEmpty
              ? null
              : _button(
                  LucideIcons.x,
                  '清除搜索',
                  () => setState(search.clear),
                  size: 16,
                ),
          enabledBorder: OutlineInputBorder(
            borderSide: BorderSide(color: line),
            borderRadius: _radius,
          ),
        ),
      ),
    );
  }

  Widget _button(
    IconData icon,
    String tooltip,
    VoidCallback? action, {
    Key? key,
    double size = 18,
    double extent = 32,
  }) => SizedBox.square(
    dimension: MediaQuery.sizeOf(context).width < 795 ? 44 : extent,
    child: IconButton(
      key: key,
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      color: body,
      disabledColor: muted.withValues(alpha: .5),
      hoverColor: accent.withValues(alpha: .08),
      onPressed: action,
      icon: Icon(icon, size: size),
    ),
  );

  Widget _heading(
    String title,
    String action,
    VoidCallback? add, {
    bool agents = false,
  }) => Padding(
    padding: const EdgeInsets.only(left: 8, top: 6, right: 2),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: type(12, color: _muted, weight: FontWeight.w600),
            ),
          ),
        ),
        if (agents && state.book.agents.isNotEmpty && search.text.isEmpty)
          _collapse('local', state.device),
        _button(LucideIcons.plus, action, add),
      ],
    ),
  );

  Widget _collapse(String id, String name) {
    final closed = collapsed.contains(id);
    return _button(
      closed ? LucideIcons.chevronRight : LucideIcons.chevronDown,
      closed ? '展开$name' : '收起$name',
      () => setState(() {
        if (closed) {
          collapsed.remove(id);
        } else {
          collapsed.add(id);
        }
      }),
      size: 14,
    );
  }

  Widget _row({
    required String id,
    required String name,
    required Widget icon,
    required Key key,
    String? subtitle,
    Widget? trailing,
    bool dim = false,
    VoidCallback? open,
  }) {
    final selected = state.selected == id;
    final count = state.prefs.hideBadges ? 0 : state.book.unread[id] ?? 0;
    return Semantics(
      selected: selected,
      child: Material(
        color: selected ? _active : Colors.transparent,
        borderRadius: _radius,
        child: InkWell(
          key: key,
          onTap: open ?? () => widget.select(id),
          borderRadius: _radius,
          hoverColor: accent.withValues(alpha: .08),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: EdgeInsets.symmetric(
              horizontal: 8,
              vertical: state.prefs.compact ? 2 : 8,
            ),
            child: Row(
              children: [
                Opacity(opacity: dim ? .55 : 1, child: icon),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type(
                          state.prefs.largeText ? 16 : 14,
                          height: 1.25,
                          color: selected
                              ? forest
                              : dim
                              ? _muted
                              : ink,
                          weight: selected ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type(12, color: _muted, height: 1.35),
                        ),
                    ],
                  ),
                ),
                if (count > 0)
                  Container(
                    margin: const EdgeInsets.only(left: 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: const BoxDecoration(
                      color: Color(0xffffc779),
                      borderRadius: _radius,
                    ),
                    child: Text(
                      count > 99 ? '99+' : '$count',
                      style: type(
                        11,
                        color: const Color(0xff342714),
                        weight: FontWeight.bold,
                      ),
                    ),
                  ),
                if (trailing != null) ...[const SizedBox(width: 5), trailing],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _presence(WorkspaceDevice? device, {required bool first}) {
    final id = device?.id ?? 'local';
    final status = device?.status ?? state.localStatus;
    final color = status == '忙碌'
        ? amber
        : status == '在线'
        ? _green
        : _muted;
    return Tooltip(
      message: device?.details ?? '本机 Harness · $status',
      child: InkWell(
        key: first && device != null ? ValueKey('host-$id') : null,
        borderRadius: _radius,
        onTap: device == null
            ? widget.devices
            : () => widget.onRemoteDevice(device.account),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: color.withValues(alpha: .12),
            borderRadius: _radius,
          ),
          child: Text(
            status,
            key: first ? ValueKey('host-status-$id') : null,
            style: type(11, color: color, height: 1.25),
          ),
        ),
      ),
    );
  }

  Widget _agent(
    String id,
    String name,
    int avatar, {
    WorkspaceDevice? device,
    required bool first,
  }) {
    final online = device?.online ?? state.session.online;
    final thread = device == null ? 'agent/$id' : 'remote/$id';
    return _row(
      id: thread,
      key: ValueKey(device == null ? 'agent-$id' : 'account-agent-$id'),
      name: name,
      subtitle: device?.name,
      dim: !online,
      icon: Stack(
        children: [
          Avatar(avatar, size: 32),
          if (online)
            Positioned(
              right: 0,
              top: 0,
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xff57d88e),
                  border: Border.all(
                    width: 1.5,
                    color: state.selected == thread ? _active : _background,
                  ),
                ),
              ),
            ),
        ],
      ),
      trailing: _presence(device, first: first),
    );
  }

  String _groupStatus(ChatGroup group) {
    if (group.archived) return '已归档';
    final home = group.homeDeviceId;
    if (home.isEmpty || home == state.localDeviceId) {
      return state.session.online ? '调度在线' : '调度离线';
    }
    if (!state.directoryReady) return '调度待同步';
    final host = state.accountDevices
        .where((device) => device.id == home)
        .firstOrNull;
    if (host?.sleeping() == true) return '调度休眠';
    return host?.reachable() == true ? '调度在线' : '调度离线';
  }

  Widget _notice(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
    child: Text(text, style: type(12, color: _muted)),
  );

  Widget _list() {
    final query = search.text.trim().toLowerCase();
    bool matches(String text) => text.toLowerCase().contains(query);
    final local = state.book.agents
        .where((a) => matches(a.member.name) || matches(state.device))
        .toList();
    final groups = state.book.groups.where((g) => matches(g.name)).toList();
    final devices = state.devices;
    final agents = <Widget>[
      if (query.isNotEmpty || !collapsed.contains('local'))
        for (final (i, agent) in local.indexed)
          _agent(
            agent.id,
            agent.member.name,
            agent.member.avatar,
            first: i == 0,
          ),
      if (state.book.agents.isEmpty && query.isEmpty)
        _notice(state.controlsOtherHosts ? '本机管理，其他设备执行' : '还没有智能体'),
    ];
    for (final device in devices) {
      final visible = device.agents.where(
        (a) => matches(a.name) || matches(device.name),
      );
      if (device.agents.isEmpty && query.isEmpty) {
        agents.add(
          _row(
            key: ValueKey('device-${device.id}'),
            id: 'device/${device.id}',
            name: device.name,
            subtitle: device.online ? '未开放智能体' : '暂无可用智能体',
            icon: SizedBox.square(
              dimension: 32,
              child: Icon(LucideIcons.monitor, color: _muted, size: 19),
            ),
            trailing: _presence(device, first: true),
            open: () => widget.onRemoteDevice(device.account),
          ),
        );
      }
      for (final (i, agent) in visible.indexed) {
        agents.add(
          _agent(
            agent.id,
            agent.name,
            agent.avatar,
            device: device,
            first: i == 0,
          ),
        );
      }
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      children: [
        _heading(
          'Agents',
          '添加智能体',
          state.ready ? widget.createAgent : null,
          agents: true,
        ),
        if (state.directoryPaused) _notice('设备目录重连中'),
        ...agents,
        if (agents.isEmpty && query.isNotEmpty) _notice('没有匹配的智能体'),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 13, 8, 3),
          child: Divider(height: 1, thickness: .5, color: _divider),
        ),
        _heading('Groups', '创建群组', state.ready ? widget.createGroup : null),
        for (final group in groups)
          _row(
            key: ValueKey('group-${group.id}'),
            id: 'group/${group.id}',
            name: group.name,
            subtitle: _groupStatus(group),
            icon: GroupIcon(state.groupIcon(group), size: 32),
          ),
        if (groups.isEmpty) _notice(query.isEmpty ? '还没有群组' : '没有匹配的群组'),
      ],
    );
  }

  Widget _account() => Container(
    constraints: const BoxConstraints(minHeight: 64),
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: _divider, width: .5)),
    ),
    child: Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: widget.openAccount,
            borderRadius: _radius,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  const Avatar(5, size: 32),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          state.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type(
                            14,
                            weight: FontWeight.w500,
                            color: ink,
                            height: 1.3,
                          ),
                        ),
                        Text(
                          '个人空间',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type(12, color: _muted, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        _button(
          LucideIcons.monitor,
          '设备与 Harness',
          widget.devices,
          key: const ValueKey('devices'),
          extent: 36,
        ),
        _button(
          LucideIcons.settings,
          '设置',
          widget.openSettings,
          key: const ValueKey('settings'),
          extent: 36,
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Material(
    color: _background,
    child: SafeArea(
      child: Column(
        children: [
          Container(
            height: paneHeaderHeight(context),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Brand(
                  size: 28,
                  onDark: Theme.of(context).brightness == Brightness.dark,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'OnAgents',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type(
                      17,
                      weight: FontWeight.w700,
                      color: ink,
                    ).copyWith(letterSpacing: -.45),
                  ),
                ),
              ],
            ),
          ),
          _search(),
          Expanded(child: _list()),
          _account(),
        ],
      ),
    ),
  );
}
