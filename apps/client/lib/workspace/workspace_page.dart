import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

import '../appearance.dart';
import '../devices/devices.dart';
import '../local/page.dart';
import '../local/setup.dart';
import '../settings/host_inspection.dart';
import '../settings/settings_page.dart';
import '../settings/update_pane.dart';
import 'agent_editor.dart';
import 'controller.dart';
import 'pane_layout.dart';
import 'group_editor.dart';
import 'group_members.dart';
import 'memo_panel.dart';
import 'remote_agent_editor.dart';
import 'sidebar.dart';
import 'thread.dart';
import 'private_facts.dart';
import 'welcome.dart';

class WorkspacePage extends StatefulWidget {
  const WorkspacePage({
    super.key,
    required this.session,
    this.directory,
    this.auth,
    required this.account,
    required this.onSignOut,
  });
  final DeviceDirectory? directory;
  final GitHubAuth? auth;
  final LocalSession session;
  final GitHubAccount account;
  final Future<void> Function() onSignOut;

  @override
  State<WorkspacePage> createState() => _WorkspacePageState();
}

class _WorkspacePageState extends State<WorkspacePage>
    with WidgetsBindingObserver {
  late final state = WorkspaceController(
    widget.session,
    widget.account,
    directory: widget.directory,
    auth: widget.auth,
  );
  final scaffold = GlobalKey<ScaffoldState>();
  final members = GlobalKey();
  final editor = GlobalKey<AgentEditorState>();
  final remoteEditor = GlobalKey<RemoteAgentEditorState>();
  bool editingRemote = false;
  ChatAgent? editing;
  bool showEditor = false;
  bool showMembers = false;
  bool drawerOpen = false;
  SettingsSection? _lastSettingsSection;
  final _observedGroupTails = <String, int>{};
  bool _notificationBaselineReady = false;
  SystemNotifications get _notifications => SystemNotifications.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    state.addListener(_considerUnreadNotification);
    unawaited(_notifications.refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState status) {
    if (status == AppLifecycleState.resumed) {
      unawaited(state.restoreSelection().catchError((Object _) {}));
    }
    if (status == AppLifecycleState.inactive ||
        status == AppLifecycleState.hidden) {
      unawaited(state.flushDraft());
    } else if (status == AppLifecycleState.resumed) {
      unawaited(_notifications.refresh());
    }
  }

  void _considerUnreadNotification() {
    if (!state.loaded) return;
    final tails = state.book.groupTails;
    if (!_notificationBaselineReady) {
      _observedGroupTails
        ..clear()
        ..addAll(tails);
      _notificationBaselineReady = true;
      return;
    }
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final readingForeground =
        (lifecycle == null || lifecycle == AppLifecycleState.resumed) &&
        (ModalRoute.isCurrentOf(context) ?? false) &&
        !drawerOpen &&
        !showEditor &&
        !showMembers;
    for (final entry in tails.entries) {
      final oldTail = _observedGroupTails[entry.key] ?? 0;
      _observedGroupTails[entry.key] = entry.value;
      if (entry.value <= oldTail ||
          (state.book.unread[entry.key] ?? 0) == 0 ||
          readingForeground && state.selected == entry.key) {
        continue;
      }
      unawaited(_notifications.notifyUnread(entry.key, entry.value));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    state.removeListener(_considerUnreadNotification);
    state.dispose();
    super.dispose();
  }

  void closeMenu() {
    if (scaffold.currentState?.isDrawerOpen == true) {
      scaffold.currentState!.closeDrawer();
    }
  }

  Future<bool> closeEditor() async {
    if (showMembers) setState(() => showMembers = false);
    if (!showEditor) return true;
    final confirmation = editingRemote
        ? remoteEditor.currentState?.mayClose()
        : editor.currentState?.mayClose();
    if (!(await confirmation ?? true) || !mounted) {
      return false;
    }
    setState(() => showEditor = false);
    return true;
  }

  Future<void> select(String id) async {
    closeMenu();
    if (state.saving || !await closeEditor() || !mounted) return;
    if (id == state.selected &&
        state.loaded &&
        state.book.thread == id &&
        state.error.isEmpty) {
      return;
    }
    await state.select(id);
  }

  Future<void> agentPanel([ChatAgent? value]) async {
    closeMenu();
    if (showEditor) {
      final same = !editingRemote && editing?.id == value?.id;
      if (!await closeEditor() || same || !mounted) return;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    setState(() {
      showMembers = false;
      editingRemote = false;
      editing = value?.deepCopy();
      showEditor = true;
    });
  }

  Future<void> remotePanel() async {
    if (showEditor) {
      final same = editingRemote;
      if (!await closeEditor() || same || !mounted) return;
    }
    if (!state.isRemote) return;
    setState(() {
      editingRemote = true;
      showEditor = true;
    });
  }

  Future<void> groupPanel({ChatGroup? group, ChatAgent? initial}) async {
    closeMenu();
    if (!await closeEditor() || !mounted) return;
    if (group != null && !state.canEditGroup) return;
    if (group == null && !state.canCreateGroup) {
      final yes = await confirm(
        context,
        '还没有可用成员',
        state.controlsOtherHosts
            ? '请在运行智能体的电脑上登录同一 OnAgents 账号，稍后再试。'
            : '先在本机创建智能体，或确认同账号设备已经同步。',
        '知道了',
      );
      if (yes && mounted) closeMenu();
      return;
    }
    await editGroup(context, state, group: group, initial: initial);
  }

  void settings([SettingsSection? section]) => _showSettings(section);

  void _showSettings(SettingsSection? section, {bool topology = false}) {
    closeMenu();
    unawaited(state.flushDraft());
    final restoreSection =
        !state.session.embedded &&
        MediaQuery.sizeOf(context).width >= SettingsPage.splitWidth;
    final initial = section ?? (restoreSection ? _lastSettingsSection : null);
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(
          state: state,
          initial: initial,
          topology: topology,
          onSectionChanged: (value) => _lastSettingsSection = value,
          onSignOut: widget.onSignOut,
          manageAgent: (agent) => agentPanel(agent),
          manageGroup: (group) => groupPanel(group: group),
        ),
      ),
    );
  }

  void models() => settings(SettingsSection.models);

  void _openDevices(BuildContext from) {
    if (!state.session.online || state.session.view?.hasDevice() != true) {
      return;
    }
    showDevices(
      from,
      widget.session,
      workspace: state,
      openTopology: () {
        if (mounted) _showSettings(SettingsSection.devices, topology: true);
      },
    );
  }

  Widget sidebarPane() => WorkspaceSidebar(
    state: state,
    select: select,
    createAgent: agentPanel,
    createGroup: groupPanel,
    openSettings: settings,
    openAccount: () => settings(SettingsSection.account),
    devices: () {
      closeMenu();
      if (state.session.online) {
        _openDevices(context);
      } else {
        settings(SettingsSection.devices);
      }
    },
    onRemoteDevice: (account) {
      closeMenu();
      if (account != null) {
        showHostStatus(context, state, account);
      } else {
        _openDevices(context);
      }
    },
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state,
    builder: (context, _) {
      // Older v3 and task-only embeddings retain the existing workspace.
      final view = widget.session.view;
      if (view != null && !view.capabilities.conversations) {
        return LocalPage(
          session: widget.session,
          onSignOut: widget.onSignOut,
          workspace: state,
        );
      }
      return LayoutBuilder(
        builder: (context, limits) {
          final phone = limits.maxWidth < 795;
          final overlay = limits.maxWidth < 1100;
          final side = phone ? 0.0 : 268.0;
          final drawer = phone
              ? Drawer(width: 295, child: sidebarPane())
              : null;
          final panelWidth = limits.maxWidth < 570 ? limits.maxWidth : 354.0;
          final panel = showMembers && state.group != null
              ? SizedBox(
                  width: panelWidth,
                  child: GroupMembers(
                    key: members,
                    state: state,
                    close: closeEditor,
                  ),
                )
              : showEditor
              ? SizedBox(
                  width: panelWidth,
                  child: editingRemote
                      ? RemoteAgentEditor(
                          key: remoteEditor,
                          state: state,
                          close: closeEditor,
                        )
                      : AgentEditor(
                          key: editor,
                          state: state,
                          source: editing,
                          close: closeEditor,
                          models: models,
                          saved: () => setState(() {
                            showEditor = false;
                          }),
                        ),
                )
              : null;
          return PopScope(
            canPop: panel == null,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop && panel != null) closeEditor();
            },
            child: Scaffold(
              key: scaffold,
              backgroundColor: surface,
              // The active dialog handles its own keyboard insets. Resizing the
              // obscured thread as well can leave less room than the composer.
              resizeToAvoidBottomInset: ModalRoute.isCurrentOf(context) ?? true,
              drawer: drawer,
              onDrawerChanged: (open) => setState(() => drawerOpen = open),
              body: Stack(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!phone) SizedBox(width: side, child: sidebarPane()),
                      // Keep the live thread and its scroll position when
                      // navigation moves between the rail and the drawer.
                      Expanded(
                        key: const ValueKey('workspace-content'),
                        child: Material(
                          color: paper,
                          child: SafeArea(
                            child: Column(
                              children: [
                                const UpdateBanner(),
                                _header(phone),
                                if (state.error.isNotEmpty)
                                  Material(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.errorContainer,
                                    child: Padding(
                                      padding: const EdgeInsets.only(left: 14),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              state.error,
                                              style: type(13, color: amber),
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: '关闭提示',
                                            onPressed: state.clearError,
                                            icon: Icon(LucideIcons.x, size: 16),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                Expanded(
                                  child: TickerMode(
                                    enabled:
                                        !(phone && drawerOpen) &&
                                        !(overlay && panel != null),
                                    child: _body(),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (panel != null && !overlay) panel,
                    ],
                  ),
                  if (panel != null && overlay) ...[
                    Positioned.fill(
                      child: ModalBarrier(
                        color: const Color(0x350d261e),
                        onDismiss: closeEditor,
                        semanticsLabel: '收起详情',
                      ),
                    ),
                    PositionedDirectional(
                      end: 0,
                      top: 0,
                      bottom: 0,
                      child: panel,
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      );
    },
  );

  Future<void> _toggleMembers() async {
    if (showEditor && !await closeEditor()) return;
    if (mounted) setState(() => showMembers = !showMembers);
  }

  void _toolSettings(ChatAgent agent) {
    if (!state.ready || state.agent != agent || state.isRemote) return;
    final thread = state.selected;
    panel<void>(
      context,
      '${agent.member.name} · 工具授权',
      ListenableBuilder(
        listenable: state,
        builder: (dialogContext, _) {
          if (state.selected != thread ||
              state.agent?.id != agent.id ||
              state.isRemote ||
              !state.supportsAgentTools) {
            return const Text('会话已变化，请重新打开工具授权。');
          }
          return AgentToolsCard(
            state: state,
            onSaved: () {
              if (dialogContext.mounted &&
                  ModalRoute.isCurrentOf(dialogContext) == true) {
                Navigator.pop(dialogContext);
              }
            },
          );
        },
      ),
    );
  }

  Widget _moreActions(ChatAgent agent) {
    final memory = state.privateFacts;
    return PopupMenuButton<String>(
      tooltip: '更多会话操作',
      icon: Badge(
        isLabelVisible: memory?.suggestions.isNotEmpty == true,
        child: const Icon(Icons.more_horiz),
      ),
      enabled: state.ready,
      itemBuilder: (_) => [
        if (state.supportsAgentTools && agent.harnessId.isEmpty)
          const PopupMenuItem(value: 'policy', child: Text('工具授权')),
        if (memory != null)
          const PopupMenuItem(
            key: ValueKey('private-facts'),
            value: 'memory',
            child: Text('私聊记忆'),
          ),
      ],
      onSelected: (action) {
        if (!mounted || !state.ready || state.agent != agent) return;
        if (action == 'policy') {
          _toolSettings(agent);
          return;
        }
        if (action == 'memory') privateFactsPanel(context, state);
      },
    );
  }

  Widget _header(bool phone) {
    final a = state.agent;
    final g = state.group;
    final accountAgent = state.remoteAgent;
    final accountDevice = state.remoteDevice;
    final remoteDeviceName = accountDevice?.name ?? '';
    final avatar = accountAgent?.avatar ?? a?.member.avatar;
    final title = accountAgent?.name ?? a?.member.name ?? g?.name ?? '我的工作台';
    final devices = g?.agentIds.map(state.memberDeviceLabel).toSet().length;
    final tools =
        a != null &&
        !state.isRemote &&
        a.harnessId.isEmpty &&
        state.supportsAgentTools;
    final caption = state.remoteUnavailable
        ? '已不在同账号目录'
        : state.isRemote
        ? '${remoteDeviceName.isNotEmpty ? remoteDeviceName : '远端设备'} · ${state.memberStatus(state.selected)}'
        : a != null
        ? '1 位智能体 · ${state.device}${a.hiddenFromAccount ? ' · 未向其他设备开放' : ''}'
        : g != null
        ? '${g.agentIds.length} 位智能体 · $devices 台设备'
        : '${state.device} · ${state.online
              ? '本机 Harness 已就绪'
              : state.session.connecting
              ? '正在启动'
              : '未连接'}';
    return LayoutBuilder(
      builder: (context, limits) {
        final large = MediaQuery.textScalerOf(context).scale(16) > 20;
        final compact = limits.maxWidth < 640 || large;
        final showAvatar = limits.maxWidth >= (large ? 460 : 360);
        return Container(
          height: paneHeaderHeight(context),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: line)),
          ),
          padding: EdgeInsets.symmetric(horizontal: phone ? 8 : 24),
          child: IconTheme.merge(
            data: IconThemeData(size: 17, color: subtle),
            child: Row(
              children: [
                if (phone)
                  IconButton(
                    tooltip: '打开导航',
                    icon: Icon(LucideIcons.menu),
                    onPressed: () => scaffold.currentState?.openDrawer(),
                  ),
                if (showAvatar && avatar != null)
                  Avatar(avatar, size: 36)
                else if (showAvatar && g != null)
                  GroupIcon(state.groupIcon(g), size: 36),
                if (showAvatar && (avatar != null || g != null))
                  const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Semantics(
                              header: true,
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type(16, weight: FontWeight.w600),
                              ),
                            ),
                          ),
                          if (g != null && !compact) ...[
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                state.groupOrigin(g),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type(11, color: subtle),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type(12, color: subtle),
                      ),
                    ],
                  ),
                ),
                if (state.isRemote) ...[
                  if (state.directoryReady &&
                      !state.remoteUnavailable &&
                      state.canCreateGroup)
                    IconButton(
                      tooltip: '发起群聊',
                      onPressed: () =>
                          groupPanel(initial: state.findAgent(state.selected)),
                      icon: Icon(LucideIcons.users),
                    ),
                  IconButton(
                    tooltip: '智能体设置',
                    onPressed: remotePanel,
                    style: IconButton.styleFrom(
                      backgroundColor: showEditor && editingRemote
                          ? tint
                          : null,
                    ),
                    icon: Icon(
                      LucideIcons.settings,
                      color: showEditor && editingRemote ? accent : subtle,
                    ),
                  ),
                ] else if (a != null) ...[
                  if (tools || state.privateFacts != null) _moreActions(a),
                  IconButton(
                    tooltip: '发起群聊',
                    onPressed: () => groupPanel(initial: a),
                    icon: Icon(LucideIcons.users),
                  ),
                  IconButton(
                    tooltip: '智能体设置',
                    onPressed: () => agentPanel(a),
                    style: IconButton.styleFrom(
                      backgroundColor: showEditor ? tint : null,
                    ),
                    icon: Icon(
                      LucideIcons.settings,
                      color: showEditor ? accent : subtle,
                    ),
                  ),
                ] else if (g != null) ...[
                  if (state.groupMemo != null && !g.archived)
                    if (!compact)
                      Tooltip(
                        message: '协同备忘录',
                        child: TextButton.icon(
                          key: const ValueKey('open-group-memo'),
                          onPressed: () => showGroupMemo(context, state),
                          icon: Icon(LucideIcons.fileText, size: 15),
                          label: Text(
                            '备忘录',
                            style: type(
                              12,
                              color: forest,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                      )
                    else
                      IconButton(
                        key: const ValueKey('open-group-memo'),
                        tooltip: '协同备忘录',
                        onPressed: () => showGroupMemo(context, state),
                        icon: Icon(LucideIcons.clipboardList, color: subtle),
                      ),
                  if (!compact)
                    Tooltip(
                      message: '群成员',
                      child: TextButton.icon(
                        onPressed: _toggleMembers,
                        style: TextButton.styleFrom(
                          backgroundColor: showMembers ? tint : null,
                        ),
                        icon: Icon(LucideIcons.users, size: 15),
                        label: Text(
                          '成员',
                          style: type(
                            12,
                            color: forest,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                    )
                  else
                    IconButton(
                      tooltip: '群成员',
                      onPressed: _toggleMembers,
                      style: IconButton.styleFrom(
                        backgroundColor: showMembers ? tint : null,
                      ),
                      icon: Icon(
                        LucideIcons.users,
                        color: showMembers ? accent : subtle,
                      ),
                    ),
                  if (state.canEditGroup)
                    IconButton(
                      tooltip: '群组设置',
                      onPressed: () => groupPanel(group: g),
                      icon: Icon(LucideIcons.settings),
                    ),
                ] else
                  IconButton(
                    tooltip: '设置',
                    onPressed: settings,
                    icon: Icon(LucideIcons.settings),
                  ),
                if (!compact) ...[
                  VerticalDivider(
                    width: 14,
                    indent: 21,
                    endIndent: 21,
                    color: line,
                  ),
                  IconButton(
                    tooltip: '我的设备',
                    onPressed:
                        state.session.online &&
                            state.session.view?.hasDevice() == true
                        ? () => _openDevices(context)
                        : () => settings(SettingsSection.devices),
                    icon: Icon(LucideIcons.monitorSmartphone, size: 17),
                  ),
                  const AppearanceToggle(),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _body() {
    if (!state.loaded && !state.online) {
      return SingleChildScrollView(child: LocalSetup(state.session));
    }
    if (state.reading || (!state.loaded && state.error.isEmpty)) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (!state.loaded || state.selected != state.book.thread) {
      return Center(
        child: OutlinedButton(
          onPressed: () => state.select(state.selected),
          child: const Text('重新连接会话'),
        ),
      );
    }
    if (state.isRemote || state.agent != null || state.group != null) {
      return ThreadPane(
        key: ValueKey(state.selected),
        state: state,
        models: models,
      );
    }
    return WorkspaceWelcome(
      state: state,
      select: select,
      add: agentPanel,
      group: groupPanel,
      devices: () => _openDevices(context),
    );
  }
}
