import 'package:flutter/material.dart' hide Action;
import 'package:lucide_icons/lucide_icons.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:onagents_demo/onagents_demo.dart';

import 'design.dart';
import 'devices/preview.dart';
import 'dialogs.dart';
import 'session.dart';
import 'local/transport.dart';
import 'tasks.dart';
import 'timeline.dart';

class WorkspacePage extends ConsumerStatefulWidget {
  const WorkspacePage(this.id, {super.key});
  final String id;
  @override
  ConsumerState<WorkspacePage> createState() => _WorkspacePageState();
}

class _WorkspacePageState extends ConsumerState<WorkspacePage> {
  bool showPane = true;
  final scaffold = GlobalKey<ScaffoldState>();
  final _workspaceFocus = FocusNode(
    debugLabel: 'Workspace shortcuts',
    skipTraversal: true,
  );

  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onPause: () => ref.read(sessionProvider).suspendForBackground(),
      onResume: () => ref.read(sessionProvider).resumeFromBackground(),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _workspaceFocus.dispose();
    super.dispose();
  }

  void select(String id) {
    if (scaffold.currentState?.isDrawerOpen == true) {
      scaffold.currentState!.closeDrawer();
    }
    // Keep keyboard navigation alive when the previous room's input goes away.
    _workspaceFocus.requestFocus();
    context.go('/room/$id');
  }

  Future<void> directory({bool inbox = false}) async {
    if (scaffold.currentState?.isDrawerOpen == true) {
      scaffold.currentState!.closeDrawer();
    }
    final selected = await panel<String>(
      context,
      inbox ? '待我处理' : '智能体',
      Consumer(
        builder: (ctx, ref, _) {
          final session = ref.watch(sessionProvider);
          final ws = session.workspace!;
          final pending = ws.rooms.where((r) => r.needsMe);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (inbox) ...[
                if (pending.isEmpty)
                  Text('所有事项都已处理。', style: type(14, color: subtle)),
                for (final room in pending)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: room.spec.direct
                        ? Avatar(ws.member(room.spec.lead).style)
                        : GroupIcon(room.spec.id),
                    title: Text(
                      ws.title(room.spec),
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      room.current!.goal,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: TaskBadge(room.current!),
                    onTap: () => Navigator.pop(ctx, room.spec.id),
                  ),
              ] else ...[
                for (final agent in ws.agents)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Avatar(agent.style),
                    title: Text(
                      agent.name,
                      style: type(15, weight: FontWeight.w600),
                    ),
                    subtitle: Text(agent.role, style: type(13, color: subtle)),
                    onTap: () => Navigator.pop(ctx, 'dm-${agent.id}'),
                    trailing: IconButton(
                      tooltip: '编辑${agent.name}',
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: !session.ready
                          ? null
                          : () {
                              Navigator.pop(ctx);
                              agentEditor(context, session, agent);
                            },
                    ),
                  ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: !session.ready
                      ? null
                      : () {
                          Navigator.pop(ctx);
                          agentEditor(context, session);
                        },
                  label: const Text('新建智能体'),
                  icon: const Icon(Icons.add_rounded, size: 20),
                ),
              ],
            ],
          );
        },
      ),
    );
    if (mounted && selected != null) select(selected);
  }

  void pane(Room room, bool desktop) {
    if (desktop) {
      setState(() => showPane = !showPane);
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      clipBehavior: Clip.antiAlias,
      builder: (ctx) => FractionallySizedBox(
        heightFactor: .9,
        child: SafeArea(
          child: TaskPane(room.spec.id, onClose: () => Navigator.pop(ctx)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    ref.listen(sessionProvider, (_, next) {
      final route = next.focus, message = next.notice;
      next.focus = null;
      next.notice = null;
      if (route == null && message == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (route != null) select(route);
        if (message != null) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(message)));
        }
      });
    });
    final ws = session.workspace;
    if (ws == null) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Brand(size: 52),
              const SizedBox(height: 16),
              if (session.status == Connection.offline) ...[
                const Text('模拟服务不可用，请检查连接与证书。'),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: session.connect,
                  child: const Text('重新连接'),
                ),
              ] else
                const Text('正在同步工作空间…'),
            ],
          ),
        ),
      );
    }
    final room = ws.findRoom(widget.id) ?? ws.rooms.first;
    final width = MediaQuery.sizeOf(context).width;
    final height =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom -
        MediaQuery.paddingOf(context).vertical;
    final short = height < 500;
    final compact = width < 760 || height < 210,
        desktop = width >= 1130 && !compact;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final right = desktop && showPane && scale < 1.4;
    final nav = Sidebar(
      session,
      room,
      select: select,
      inbox: () => directory(inbox: true),
      agents: directory,
      settings: () {
        if (scaffold.currentState?.isDrawerOpen == true) {
          scaffold.currentState!.closeDrawer();
        }
        preferences(context);
      },
      newRoom: () {
        if (scaffold.currentState?.isDrawerOpen == true) {
          scaffold.currentState!.closeDrawer();
        }
        roomEditor(context, session);
      },
    );
    void toggle() => pane(room, desktop && scale < 1.4);
    final conversation = Column(
      children: [
        if (height >= 190)
          _Header(
            room,
            session,
            compact: compact,
            hasPane: right,
            toggle: toggle,
            openList: () => scaffold.currentState?.openDrawer(),
          ),
        const Divider(),
        if (!session.online)
          ColoredBox(
            color: const Color(0xfffff6e8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  const Icon(Icons.cloud_off_outlined, color: amber, size: 18),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      session.status == Connection.offline
                          ? '已离线 · 仅可查阅和编辑草稿'
                          : '同步中…',
                      style: type(13, color: amber),
                    ),
                  ),
                  TextButton(
                    onPressed: session.status == Connection.offline
                        ? session.connect
                        : null,
                    child: const Text('重新连接'),
                  ),
                ],
              ),
            ),
          ),
        if (!short && !right && room.current != null)
          Semantics(
            button: true,
            container: true,
            hint: '查看任务详情',
            child: Material(
              color: paper,
              child: InkWell(
                onTap: toggle,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 11,
                  ),
                  child: Row(
                    children: [
                      const SizedBox(
                        width: 50,
                        child: Landscape(height: 33, radius: 7),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Text(
                          '项目周报',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type(14, weight: FontWeight.w600),
                        ),
                      ),
                      TaskBadge(room.current!),
                      const SizedBox(width: 8),
                      const Icon(LucideIcons.chevronRight, size: 16),
                    ],
                  ),
                ),
              ),
            ),
          ),
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 920),
              child: Timeline(room, session, key: ValueKey(room.spec.id)),
            ),
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: Composer(
            short: short,
            session,
            room,
            key: ValueKey('compose-${session.generation}-${room.spec.id}'),
          ),
        ),
      ],
    );
    return CallbackShortcuts(
      bindings: {
        for (var i = 0; i < ws.rooms.length && i < 9; i++)
          SingleActivator(
            [
              LogicalKeyboardKey.digit1,
              LogicalKeyboardKey.digit2,
              LogicalKeyboardKey.digit3,
              LogicalKeyboardKey.digit4,
              LogicalKeyboardKey.digit5,
              LogicalKeyboardKey.digit6,
              LogicalKeyboardKey.digit7,
              LogicalKeyboardKey.digit8,
              LogicalKeyboardKey.digit9,
            ][i],
            control: true,
          ): () =>
              select(ws.rooms[i].spec.id),
      },
      child: Focus(
        focusNode: _workspaceFocus,
        autofocus: true,
        child: Scaffold(
          key: scaffold,
          drawer: compact
              ? Drawer(
                  width: 304,
                  backgroundColor: sidebar,
                  child: SafeArea(child: nav),
                )
              : null,
          body: SafeArea(
            child: Row(
              children: [
                if (!compact) ...[
                  SizedBox(width: width < 940 ? 218 : 252, child: nav),
                ],
                Expanded(child: conversation),
                if (right) ...[
                  const VerticalDivider(width: 1),
                  SizedBox(
                    width: width > 1350 ? 330 : 304,
                    child: TaskPane(room.spec.id, onClose: toggle),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(
    this.room,
    this.session, {
    required this.compact,
    required this.toggle,
    required this.openList,
    required this.hasPane,
  });
  final Room room;
  final Session session;
  final bool compact, hasPane;
  final VoidCallback toggle, openList;
  @override
  Widget build(BuildContext context) {
    final ws = session.workspace!, spec = room.spec;
    final members = spec.members.map(ws.member).toList();
    final hasItems = ws.rooms.any((r) => r.needsMe);
    final width = MediaQuery.sizeOf(context).width;
    void edit() {
      if (spec.direct) {
        agentEditor(context, session, members.single);
      } else {
        roomEditor(context, session, room);
      }
    }

    return SizedBox(
      height: compact ? 62 : 80,
      child: Padding(
        padding: EdgeInsets.only(
          left: compact ? 5 : 30,
          right: compact ? 6 : 20,
        ),
        child: Row(
          children: [
            if (compact)
              IconButton(
                tooltip: '切换会话',
                onPressed: openList,
                icon: Badge(
                  isLabelVisible: hasItems,
                  backgroundColor: const Color(0xffe98649),
                  child: const Icon(LucideIcons.menu, color: ink, size: 21),
                ),
              ),
            if (!compact) ...[
              if (spec.direct)
                Avatar(members.single.style, size: 42)
              else
                GroupIcon(spec.id, size: 42),
              const SizedBox(width: 13),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ws.title(spec),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type(
                      compact ? 17 : 20,
                      weight: FontWeight.bold,
                      height: 1.28,
                    ),
                  ),
                  if (MediaQuery.textScalerOf(context).scale(14) < 20) ...[
                    const SizedBox(height: 3),
                    Text(
                      [
                        if (compact) '模拟',
                        if (spec.direct)
                          members.single.role
                        else
                          '${members.length} 位智能体',
                        if (!compact && !spec.direct)
                          '负责人 ${ws.member(spec.lead).name}',
                      ].join('  ·  '),
                      style: type(
                        compact ? 11 : 12.5,
                        color: subtle,
                        height: 1.22,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            if (compact)
              IconButton(
                tooltip: '多设备协作示例',
                onPressed: () => previewDevices(context),
                icon: const Icon(LucideIcons.monitorSmartphone, size: 20),
              ),
            if (!spec.direct && (!compact || width >= 396))
              Tooltip(
                message: '成员与权限',
                child: InkWell(
                  onTap: edit,
                  borderRadius: BorderRadius.circular(22),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AvatarStack(members, size: compact ? 29 : 36),
                        if (!compact) ...[
                          const SizedBox(width: 5),
                          const Icon(LucideIcons.chevronDown, size: 14),
                        ],
                      ],
                    ),
                  ),
                ),
              )
            else
              IconButton(
                tooltip: spec.direct ? '编辑智能体' : '成员与权限',
                onPressed: !session.ready && spec.direct ? null : edit,
                icon: Icon(
                  spec.direct ? LucideIcons.pencil : LucideIcons.users,
                  size: 18,
                ),
              ),
            if (!compact)
              const SizedBox(height: 23, child: VerticalDivider(width: 24)),
            IconButton(
              tooltip: hasPane ? '隐藏任务栏' : '任务详情',
              onPressed: toggle,
              color: hasPane ? forest : body,
              icon: Icon(
                compact ? LucideIcons.listChecks : LucideIcons.panelRight,
                size: 20,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class Sidebar extends StatefulWidget {
  const Sidebar(
    this.session,
    this.room, {
    super.key,
    required this.select,
    required this.inbox,
    required this.agents,
    required this.settings,
    required this.newRoom,
  });
  final Session session;
  final Room room;
  final ValueChanged<String> select;
  final VoidCallback inbox, agents, settings, newRoom;
  @override
  State<Sidebar> createState() => _SidebarState();
}

class _SidebarState extends State<Sidebar> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final workspace = session.workspace!;
    final count = workspace.rooms.where((r) => r.needsMe).length;
    final matches = workspace.rooms.where(
      (r) => workspace
          .title(r.spec)
          .toLowerCase()
          .contains(query.trim().toLowerCase()),
    );
    return Material(
      color: sidebar,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 24, 18, 24),
            child: Row(
              children: [
                const Brand(size: 32, onDark: true),
                const SizedBox(width: 10),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'OnAgents',
                      style: type(
                        22,
                        color: Colors.white,
                        weight: FontWeight.w700,
                      ).copyWith(letterSpacing: -.7),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                const Label('模拟', fg: navText, bg: Color(0x20ffffff)),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(3, 3, 3, 14),
                  child: TextField(
                    onChanged: (s) => setState(() => query = s),
                    cursorColor: gold,
                    style: type(14, color: Colors.white),
                    decoration: InputDecoration(
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: navSecondary),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                      isDense: true,
                      fillColor: const Color(0x16ffffff),
                      filled: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 14),
                      hintText: '搜索会话',
                      hintStyle: type(13, color: navSecondary),
                      prefixIcon: const Icon(
                        LucideIcons.search,
                        size: 19,
                        color: navSecondary,
                      ),
                      prefixIconConstraints: const BoxConstraints(minWidth: 38),
                    ),
                  ),
                ),
                _NavItem(
                  '待我处理',
                  const Icon(LucideIcons.inbox, color: navText, size: 19),
                  onTap: widget.inbox,
                  extra: count > 0
                      ? Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: gold,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            '$count',
                            style: type(
                              11,
                              color: sidebar,
                              weight: FontWeight.w700,
                            ),
                          ),
                        )
                      : null,
                ),
                if (localAvailable && remoteUrl.isEmpty)
                  _NavItem(
                    '返回本机工作台',
                    const Icon(LucideIcons.monitor, color: navText, size: 20),
                    onTap: () => context.go('/local'),
                  ),
                _NavItem(
                  '我的设备',
                  const Icon(
                    LucideIcons.monitorSmartphone,
                    color: navText,
                    size: 20,
                  ),
                  extra: const Label('模拟', fg: navText, bg: Color(0x20ffffff)),
                  onTap: () => previewDevices(context),
                ),
                _NavItem(
                  '智能体',
                  const Icon(LucideIcons.bot, color: navText, size: 20),
                  onTap: widget.agents,
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(6, 14, 6, 8),
                  child: Divider(color: Color(0x22ffffff)),
                ),
                for (final direct in [false, true]) ...[
                  Padding(
                    padding: const EdgeInsets.only(left: 12, top: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            direct ? '私聊' : '群聊',
                            style: type(
                              12,
                              color: navSecondary,
                              weight: FontWeight.w500,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: !session.ready
                              ? null
                              : direct
                              ? () => agentEditor(context, session)
                              : widget.newRoom,
                          tooltip: direct ? '添加智能体' : '新建群聊',
                          icon: const Icon(
                            LucideIcons.plus,
                            color: navSecondary,
                            size: 17,
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final r in matches.where((r) => r.spec.direct == direct))
                    _NavItem(
                      workspace.title(r.spec),
                      direct
                          ? Avatar(
                              workspace.member(r.spec.lead).style,
                              size: 31,
                            )
                          : GroupIcon(r.spec.id, size: 31),
                      selected: r.spec.id == widget.room.spec.id,
                      onTap: () => widget.select(r.spec.id),
                      extra: r.needsMe ? const Dot(gold, size: 7) : null,
                    ),
                ],
                if (matches.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      '没有匹配的会话',
                      style: type(13, color: navSecondary),
                    ),
                  ),
                const SizedBox(height: 16),
              ],
            ),
          ),
          const Divider(color: Color(0x22ffffff)),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 22),
            child: Row(
              children: [
                const Avatar(-1, size: 36),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '小林',
                        style: type(
                          15,
                          color: Colors.white,
                          weight: FontWeight.w600,
                        ),
                      ),
                      Row(
                        children: [
                          Dot(session.online ? const Color(0xff86dcb4) : gold),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              session.online
                                  ? (session.network ? '模拟 WSS' : '个人空间')
                                  : '离线',
                              style: type(12, color: navSecondary),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: widget.settings,
                  tooltip: '设置',
                  icon: const Icon(
                    LucideIcons.settings,
                    color: navText,
                    size: 19,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem(
    this.name,
    this.icon, {
    required this.onTap,
    this.selected = false,
    this.extra,
  });
  final String name;
  final Widget icon;
  final VoidCallback onTap;
  final Widget? extra;
  final bool selected;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Semantics(
      selected: selected,
      button: true,
      child: Material(
        borderRadius: BorderRadius.circular(11),
        color: selected ? const Color(0xff32564d) : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(11),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                SizedBox(width: 31, child: Center(child: icon)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    name,
                    style: type(
                      14.5,
                      color: selected ? Colors.white : navText,
                      weight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (extra != null) ...[const SizedBox(width: 6), extra!],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
