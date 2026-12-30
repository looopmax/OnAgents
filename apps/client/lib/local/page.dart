import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import '../settings/model_settings_page.dart';
import '../settings/remote_sessions_page.dart';
import '../devices/devices.dart';
import '../collaboration/desk.dart';
import '../collaboration/status.dart' show collaborationCaption;
import 'setup.dart';
import 'task.dart';
import 'team_form.dart';

class LocalPage extends StatefulWidget {
  const LocalPage({super.key, this.transport, this.session, this.onSignOut})
    : assert((transport == null) != (session == null));
  final LocalTransport? transport;
  final LocalSession? session;
  final VoidCallback? onSignOut;
  @override
  State<LocalPage> createState() => _LocalPageState();
}

class _LocalPageState extends State<LocalPage> with WidgetsBindingObserver {
  late final LocalSession session;
  bool drafting = false;
  String? activeSpace;
  bool get collaborating =>
      session.online &&
      activeSpace != null &&
      session.view?.hosts.hasCollaboration() == true &&
      activeSpace == session.view?.hosts.spaceId;
  void openSpace() {
    closeMenu();
    setState(() => activeSpace = session.view?.hosts.spaceId);
  }

  int? composingFor;
  final entries = <int, LocalEntry>{};
  final scaffold = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
    session = widget.session ?? LocalSession(widget.transport!);
    if (widget.session == null && session.embedded) {
      WidgetsBinding.instance.addObserver(this);
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == AppLifecycleState.paused ||
          state == AppLifecycleState.hidden) {
        session.pause();
        return;
      }
    }
    if (widget.session == null) session.connect();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        session.pause();
      case AppLifecycleState.inactive:
      case AppLifecycleState.resumed:
        // A split-screen window can become visible before it gets focus.
        // resume() only reconnects after a real pause.
        session.resume();
    }
  }

  @override
  void dispose() {
    if (widget.session == null && session.embedded) {
      WidgetsBinding.instance.removeObserver(this);
    }
    if (widget.session == null) session.dispose();
    super.dispose();
  }

  void closeMenu() {
    if (scaffold.currentState?.isDrawerOpen == true) {
      scaffold.currentState!.closeDrawer();
    }
  }

  Future<void> stop() async {
    final displayed = session.view!;
    final busy = displayed.busyTask;
    final row = displayed.history.where((row) => row.id == busy).firstOrNull;
    final name = row == null ? '任务 #$busy' : '「${row.goal}」';
    final action = session.installing
        ? '安装将中断，已下载的部分可以续传。'
        : displayed.hosts.collaboration.activeId.isNotEmpty
        ? '正在处理的跨设备请求会中断，未完成的草稿不会回传或自动重跑。'
        : busy != 0
        ? '正在生成的任务会中断，未完成的草稿不会保存。下次需要你确认重试。\n\n$name'
        : '停止后无法继续执行任务，历史成果将保留在这台电脑。';
    final yes = await confirm(
      context,
      '停止本机服务？',
      session.embedded
          ? '本机数据会保留。切回前台时服务仍会保持停止，你可以在工作台重新启动。'
          : '$action\n\n如果只是关闭窗口，服务会继续运行。',
      '停止服务',
    );
    if (yes && mounted) {
      await session.submit(
        Operation.STOP_HOST,
        expectedActivity: displayed.activityId,
      );
    }
  }

  Future<void> select(int id) async {
    closeMenu();
    await session.refresh(select: id);
    if (mounted && session.task?.row.id == id) {
      setState(() {
        drafting = false;
        activeSpace = null;
      });
    }
  }

  void compose([Team? team]) {
    final pending = session.view?.pendingByTeam[team?.id];
    if (pending != null) {
      select(pending);
      return;
    }
    closeMenu();
    setState(() {
      activeSpace = null;
      drafting = true;
      composingFor = team?.id;
    });
  }

  Future<void> configure([Team? current]) async {
    closeMenu();
    final before = session.view!;
    final edit = await teamForm(
      context,
      editor: before.member,
      current: current,
      takenNames: {
        for (final team in before.teams)
          if (team.id != current?.id) team.name,
      },
    );
    if (!mounted || edit == null) return;
    if (!await session.submit(Operation.SAVE_TEAM, team: edit) || !mounted) {
      return;
    }
    final saved = session.view!.teams
        .where((t) => t.name == edit.name)
        .firstOrNull;
    if (saved != null && session.supportsInference) compose(saved);
  }

  Widget _sidebar() {
    final view = session.online ? session.view : null;
    final member = view?.hasMember() == true ? view!.member : null;
    final current = drafting || collaborating ? null : session.task?.row.id;
    return Material(
      color: sidebar,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(21, 24, 17, 24),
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
                  const Label('本机', fg: navText, bg: Color(0x20ffffff)),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                children: [
                  if (member != null && session.ready)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: FilledButton.icon(
                        onPressed: session.sending ? null : () => compose(),
                        icon: const Icon(LucideIcons.plus, size: 19),
                        label: const Text('新任务'),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xffd7efdc),
                          foregroundColor: sidebar,
                        ),
                      ),
                    ),
                  if (view != null) ...[
                    _Nav(
                      leading: member == null
                          ? const Icon(LucideIcons.userPlus, color: navText)
                          : Avatar(member.avatar, size: 34),
                      title: member?.name ?? '创建成员',
                      trailing: LucideIcons.edit3,
                      onTap: () {
                        closeMenu();
                        editMember(context, session);
                      },
                    ),
                    if (view.hasDevice())
                      _Nav(
                        key: const ValueKey('devices'),
                        leading: const Icon(
                          LucideIcons.monitorSmartphone,
                          color: navText,
                          size: 22,
                        ),
                        title: '我的设备',
                        caption: view.hasHosts() && view.hosts.peers.isNotEmpty
                            ? !session.online
                                  ? '个人空间 · 未连接'
                                  : view.hosts.paused
                                  ? '个人空间 · 已暂停'
                                  : '个人空间 · ${view.hosts.peers.where((p) => p.online).length + 1}/${view.hosts.peers.length + 1} 台在线'
                            : view.hasDiscovery()
                            ? '发现中 · 附近 ${view.discovery.nearby.length} 台'
                            : '${view.device.name} · ${view.device.platform}',
                        trailing: LucideIcons.chevronRight,
                        onTap: () {
                          closeMenu();
                          showDevices(context, session, openSpace: openSpace);
                        },
                      ),
                    if (view.hosts.hasCollaboration())
                      _Nav(
                        key: const ValueKey('collaboration'),
                        leading: const Icon(
                          LucideIcons.messagesSquare,
                          color: navText,
                          size: 22,
                        ),
                        title: '跨设备协作',
                        caption: collaborationCaption(view.hosts),
                        selected: collaborating,
                        onTap: openSpace,
                      ),
                    if (session.supportsModels)
                      _Nav(
                        leading: const Icon(LucideIcons.cpu, color: navText),
                        title: '本地模型',
                        trailing:
                            (view.hasLocalModel()
                                ? view.localModel.stage == InstallStage.READY
                                : !view.apiDefault && session.ready)
                            ? LucideIcons.check
                            : LucideIcons.chevronRight,
                        onTap: () {
                          closeMenu();
                          modelSettings(context, session);
                        },
                      ),
                    _Nav(
                      key: const ValueKey('model-provider'),
                      leading: const Icon(LucideIcons.settings, color: navText),
                      title: '模型接口设置',
                      caption: view.apiDefault ? '当前使用 API' : '当前使用本机模型',
                      trailing: LucideIcons.chevronRight,
                      onTap: () {
                        closeMenu();
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const ModelSettingsPage(),
                          ),
                        );
                      },
                    ),
                    if (!session.embedded)
                      _Nav(
                        key: const ValueKey('remote-sessions'),
                        leading: const Icon(LucideIcons.cloud, color: navText),
                        title: '跨设备会话',
                        caption: '同步查看 / 接续输入',
                        trailing: LucideIcons.chevronRight,
                        onTap: () {
                          closeMenu();
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const RemoteSessionsPage(),
                            ),
                          );
                        },
                      ),
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        vertical: 16,
                        horizontal: 6,
                      ),
                      child: Divider(color: Color(0x22ffffff)),
                    ),
                    if (member != null) ...[
                      Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '我的小组',
                                style: type(12, color: navSecondary),
                              ),
                            ),
                            IconButton(
                              tooltip: view.teams.length >= 16
                                  ? '最多保存 16 个小组'
                                  : '新建小组',
                              onPressed:
                                  session.sending || view.teams.length >= 16
                                  ? null
                                  : () => configure(),
                              icon: const Icon(LucideIcons.plus, size: 18),
                              color: navText,
                              disabledColor: const Color(0x55ffffff),
                            ),
                          ],
                        ),
                      ),
                      if (view.teams.isEmpty)
                        _Nav(
                          title: '创建第一个小组',
                          leading: const Icon(
                            LucideIcons.users,
                            size: 20,
                            color: navText,
                          ),
                          onTap: () => configure(),
                        ),
                      for (final team in view.teams)
                        _Nav(
                          key: ValueKey('team-${team.id}'),
                          leading: TeamPortrait(team),
                          title: team.name,
                          selected:
                              !collaborating &&
                              (drafting
                                  ? composingFor == team.id
                                  : session.task?.row.teamId == team.id),
                          caption: view.pendingByTeam.containsKey(team.id)
                              ? '继续任务'
                              : '3 位成员',
                          onTap: () {
                            if (session.supportsInference ||
                                view.pendingByTeam.containsKey(team.id)) {
                              compose(team);
                            } else {
                              configure(team);
                            }
                          },
                          action: IconButton(
                            tooltip: view.pendingByTeam.containsKey(team.id)
                                ? '请先验收或取消当前任务'
                                : '编辑${team.name}',
                            onPressed:
                                session.sending ||
                                    view.pendingByTeam.containsKey(team.id)
                                ? null
                                : () => configure(team),
                            icon: const Icon(LucideIcons.edit3, size: 15),
                            color: navSecondary,
                            disabledColor: const Color(0x55ffffff),
                          ),
                        ),
                      const SizedBox(height: 20),
                    ],
                    if (session.supportsInference || view.total > 0)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
                        child: Text(
                          '任务记录',
                          style: type(12, color: navSecondary),
                        ),
                      ),
                    if (session.supportsInference && view.total == 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Text(
                          '新任务会保存在这里',
                          style: type(13, color: navSecondary),
                        ),
                      ),
                    for (final row in view.history)
                      _Nav(
                        key: ValueKey('history-${row.id}'),
                        leading: Icon(
                          row.stage == Stage.ACCEPTED
                              ? LucideIcons.fileCheck
                              : LucideIcons.fileText,
                          color: row.stage == Stage.ACCEPTED
                              ? const Color(0xffaaddb4)
                              : navText,
                          size: 19,
                        ),
                        title: row.goal,
                        caption: row.teamId == 0
                            ? phaseLabel(row.stage)
                            : '${phaseLabel(row.stage)} · ${row.teamName}',
                        selected: current == row.id,
                        onTap: () => select(row.id),
                      ),
                    if (view.total > 40)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            onPressed: session.offset == 0
                                ? null
                                : () => session.refresh(
                                    page: session.offset - 40,
                                  ),
                            icon: const Icon(
                              LucideIcons.chevronLeft,
                              color: navText,
                            ),
                            tooltip: '上一页',
                          ),
                          Text(
                            '${session.offset ~/ 40 + 1} / ${(view.total / 40).ceil()}',
                            style: type(13, color: navSecondary),
                          ),
                          IconButton(
                            onPressed: session.offset + 40 >= view.total
                                ? null
                                : () => session.refresh(
                                    page: session.offset + 40,
                                  ),
                            icon: const Icon(
                              LucideIcons.chevronRight,
                              color: navText,
                            ),
                            tooltip: '下一页',
                          ),
                        ],
                      ),
                  ] else
                    _Nav(
                      leading: const Icon(LucideIcons.monitor, color: navText),
                      title: '本机工作台',
                      selected: true,
                      onTap: closeMenu,
                    ),
                ],
              ),
            ),
            if (widget.onSignOut != null)
              ListTile(
                leading: const Icon(LucideIcons.github, color: navText),
                title: Text('GitHub 账户', style: type(14, color: navText)),
                trailing: IconButton(
                  tooltip: '退出登录',
                  icon: const Icon(LucideIcons.logOut, color: navText),
                  onPressed: () async {
                    closeMenu();
                    if (await confirm(
                          context,
                          '退出登录？',
                          '将退出这台设备上的账号，保留本机资料。',
                          '退出',
                        ) &&
                        mounted) {
                      widget.onSignOut!();
                    }
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _top(bool compact, Task? task, Team? group) {
    final online = session.online;
    return Container(
      height: 76,
      padding: EdgeInsets.only(left: compact ? 8 : 28, right: compact ? 8 : 22),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: line)),
      ),
      child: Row(
        children: [
          if (Navigator.of(context).canPop())
            IconButton(
              onPressed: () => Navigator.pop(context),
              icon: const Icon(LucideIcons.arrowLeft),
              tooltip: '返回会话',
            ),
          if (compact)
            IconButton(
              onPressed: () => scaffold.currentState?.openDrawer(),
              icon: const Icon(LucideIcons.menu),
              tooltip: '打开导航',
            ),
          if (collaborating)
            IconButton(
              onPressed: () => setState(() => activeSpace = null),
              tooltip: '返回本机工作台',
              icon: const Icon(LucideIcons.arrowLeft),
            )
          else if ((task != null || group != null) && !compact) ...[
            if (group != null)
              TeamPortrait(group, size: 39)
            else
              Avatar(task!.member.avatar, size: 39),
            const SizedBox(width: 11),
          ],
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  collaborating
                      ? '跨设备协作'
                      : group?.name ?? task?.member.name ?? '本机工作台',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type(18, weight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Dot(online ? teal : muted),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        online
                            ? session.view!.hasDevice()
                                  ? '${session.view!.device.name} · ${session.view!.device.platform} · ${session.view!.hasDiscovery() ? "发现中" : "运行中"}'
                                  : '本机服务运行中'
                            : session.connecting
                            ? '正在连接'
                            : session.stopped
                            ? '服务已停止'
                            : '服务未连接',
                        style: type(12, color: subtle),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (online) ...[
            if (compact && session.view!.hasDevice())
              IconButton(
                onPressed: () =>
                    showDevices(context, session, openSpace: openSpace),
                tooltip: '我的设备',
                icon: const Icon(LucideIcons.monitorSmartphone, size: 20),
              ),
            if (compact &&
                !collaborating &&
                session.ready &&
                session.view!.hasMember())
              IconButton(
                onPressed: () => compose(),
                icon: const Icon(LucideIcons.plus),
                tooltip: '新任务',
              ),
            if (!compact && session.supportsModels)
              TextButton.icon(
                onPressed: () => modelSettings(context, session),
                icon: const Icon(LucideIcons.cpu, size: 17),
                label: Text(
                  session.ready
                      ? session.view!.model.name.split(' · ').first
                      : modelStatus(session.view!.model),
                ),
              ),
            const SizedBox(width: 6),
            IconButton(
              onPressed: session.sending ? null : stop,
              icon: const Icon(LucideIcons.power, size: 19),
              tooltip: '停止本机服务',
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: session.changes,
    builder: (context, _) => LayoutBuilder(
      builder: (context, limits) => _workspace(limits.maxWidth < 790),
    ),
  );

  Widget _workspace(bool compact) {
    final task = session.online && !drafting ? session.task : null;
    final group = task?.hasTeam() == true
        ? task!.team
        : session.online && drafting
        ? session.view!.teams.where((t) => t.id == composingFor).firstOrNull
        : null;
    final setup =
        !session.online || !session.view!.hasMember() || !session.ready;
    return Scaffold(
      key: scaffold,
      drawer: compact ? Drawer(width: 260, child: _sidebar()) : null,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!compact) SizedBox(width: 250, child: _sidebar()),
          Expanded(
            child: SafeArea(
              child: Column(
                children: [
                  _top(compact, task, group),
                  if (session.error.isNotEmpty)
                    ColoredBox(
                      color: const Color(0xfffff4e6),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 20, right: 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                session.error,
                                style: type(13, color: amber),
                              ),
                            ),
                            IconButton(
                              onPressed: session.clearError,
                              icon: const Icon(LucideIcons.x, size: 17),
                              tooltip: '关闭提示',
                            ),
                          ],
                        ),
                      ),
                    ),
                  Expanded(
                    child: collaborating
                        ? CollaborationDesk(
                            session,
                            key: ValueKey(activeSpace),
                            create: () => editMember(context, session),
                          )
                        : task != null
                        ? LocalTaskPage(
                            session,
                            task,
                            key: ValueKey(task.row.id),
                          )
                        : setup
                        ? LocalSetup(session)
                        : NewLocalTask(
                            session,
                            key: ValueKey('compose-${group?.id ?? 0}'),
                            team: group,
                            entry: entries.putIfAbsent(
                              group?.id ?? 0,
                              LocalEntry.new,
                            ),
                            onStarted: () => setState(() {
                              entries.remove(group?.id ?? 0);
                              drafting = false;
                            }),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Nav extends StatelessWidget {
  const _Nav({
    super.key,
    required this.leading,
    required this.title,
    required this.onTap,
    this.trailing,
    this.action,
    this.caption,
    this.selected = false,
  });
  final Widget leading;
  final String title;
  final VoidCallback onTap;
  final IconData? trailing;
  final Widget? action;
  final String? caption;
  final bool selected;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Material(
      color: selected ? const Color(0xff33584f) : Colors.transparent,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        hoverColor: const Color(0x11ffffff),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 11),
          child: Row(
            children: [
              SizedBox(width: 34, child: Center(child: leading)),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: type(
                        14,
                        color: navText,
                        weight: selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (caption != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          caption!,
                          style: type(12, color: navSecondary),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ),
              if (trailing != null)
                Icon(trailing, color: navSecondary, size: 16),
              ?action,
            ],
          ),
        ),
      ),
    ),
  );
}
