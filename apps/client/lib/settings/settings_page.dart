import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import '../appearance.dart';
import '../collaboration/agents.dart';
import '../devices/devices.dart';
import '../devices/metrics.dart';
import '../devices/topology.dart';
import '../diagnostics.dart';
import '../workspace/agent_editor.dart';
import '../workspace/controller.dart';
import 'about_pane.dart';
import 'acp_details.dart';
import 'archive.dart';
import 'device_naming.dart';
import 'host_inspection.dart';
import 'harness_manager.dart';
import 'model_overview.dart';
import 'model_settings_page.dart';
import 'notification_settings.dart';
import 'rows.dart';
import 'settings_scroll.dart';
import 'task_sync.dart';
import 'tool_permission_settings.dart';
import 'update_lifecycle.dart';
import 'update_pane.dart';

enum SettingsSection {
  account(
    '账户',
    '账户',
    LucideIcons.userCircle,
    '查看你的账户详情',
    '姓名 用户名 GitHub 个人资料 退出登录',
  ),
  security(
    '账户',
    '登录与安全',
    LucideIcons.shieldCheck,
    '管理这台设备上的登录状态',
    'GitHub 退出登录',
  ),
  general('应用', '常规', LucideIcons.settings, '设置本机聊天习惯', '输入 发送 回车 换行'),
  appearance('应用', '外观', LucideIcons.sun, '调整文字大小和列表间距', '字体 文字 紧凑模式'),
  notifications('应用', '通知', LucideIcons.bell, '控制工作台内的提醒', '未读 数字角标'),
  shortcuts('应用', '键盘快捷键', LucideIcons.keyboard, '常用的键盘操作', '发送 换行 Enter'),
  updates(
    '应用',
    '版本与更新',
    LucideIcons.arrowDownToLine,
    '自动检查新版本与即时配置更新',
    '更新 升级 版本 重启 自动安装 热更',
  ),
  devices(
    '设备与智能体',
    '设备与 Harness',
    LucideIcons.monitor,
    '查看运行状态与已关联的设备',
    '设备名 本机服务 启动 停止 连接 在线 关联 设备运行状态 临时授权 挂接 ACP Agents 智能体 拓扑 可达性 Coordinator',
  ),
  models(
    '设备与智能体',
    '模型与推理',
    LucideIcons.cpu,
    '为这台设备上的智能体选择默认模型',
    '模型接口 API OpenAI DeepSeek Moonshot Ollama 本地模型 GGUF 下载 密钥',
  ),
  agents(
    '设备与智能体',
    '智能体与群组',
    LucideIcons.users,
    '管理本机智能体和群组成员',
    'Agents Groups 职责 行为 指令',
  ),
  permissions(
    '数据与隐私',
    '资料与授权',
    LucideIcons.shield,
    '了解智能体可以使用哪些资料',
    '文件 权限 访问范围 开放 任务同步 记录 共享',
  ),
  sync(
    '数据与隐私',
    '会话与同步',
    LucideIcons.refreshCw,
    '查看哪些内容保存在设备上，哪些会发送到其他地方',
    '聊天记录 草稿 私聊 直连 账号目录 跨设备编辑 中继 任务同步 云端 记忆 隐私',
  ),
  storage(
    '数据与隐私',
    '设备存储',
    LucideIcons.folder,
    '查看本机资料和存储情况',
    '磁盘 保存 历史 诊断 故障 导出 关于 OnAgents 版本 数据目录 配置文件',
  );

  const SettingsSection(
    this.section,
    this.title,
    this.icon,
    this.caption,
    this.terms,
  );
  final String section, title, caption, terms;
  final IconData icon;
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.state,
    required this.onSignOut,
    this.devices,
    required this.manageAgent,
    required this.manageGroup,
    this.initial,
    this.topology = false,
    this.onSectionChanged,
  });
  static const splitWidth = 760.0;
  final WorkspaceController state;
  final SettingsSection? initial;
  final bool topology;
  final ValueChanged<SettingsSection>? onSectionChanged;
  final Future<void> Function() onSignOut;
  final ValueChanged<BuildContext>? devices;
  final ValueChanged<ChatAgent> manageAgent;
  final ValueChanged<ChatGroup> manageGroup;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  WorkspaceController get state => widget.state;
  final search = TextEditingController();
  var modelDraft = ModelEditorDraft();

  @override
  void didUpdateWidget(SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.account.id != state.account.id) {
      modelDraft = ModelEditorDraft();
    }
  }

  late SettingsSection section = widget.initial ?? SettingsSection.account;
  late bool showDetail = widget.initial != null;
  String query = '';
  late bool topology = widget.topology;

  bool get showTopology => section == SettingsSection.devices && topology;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void _open(SettingsSection page) {
    widget.onSectionChanged?.call(page);
    setState(() {
      section = page;
      topology = page == SettingsSection.devices && query.contains('拓扑');
      showDetail = true;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state,
    builder: (context, _) => LayoutBuilder(
      builder: (context, limits) {
        final available =
            limits.maxWidth - MediaQuery.paddingOf(context).horizontal;
        final compact = available < SettingsPage.splitWidth;
        final navWidth = (available * .2).clamp(216.0, 272.0);
        final panel = Theme.of(context).colorScheme.surface;
        return PopScope(
          canPop: !compact || !showDetail,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && compact && showDetail) {
              setState(() => showDetail = false);
            }
          },
          child: Scaffold(
            backgroundColor: surface,
            body: SafeArea(
              child: Column(
                children: [
                  if (compact && showDetail)
                    Material(
                      color: panel,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: Row(
                          children: [
                            TextButton.icon(
                              onPressed: () =>
                                  setState(() => showDetail = false),
                              icon: const Icon(LucideIcons.arrowLeft, size: 16),
                              label: const Text('设置'),
                            ),
                            const Spacer(),
                            const AppearanceToggle(),
                          ],
                        ),
                      ),
                    ),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!compact || !showDetail)
                          Container(
                            width: compact ? available : navWidth,
                            decoration: BoxDecoration(
                              color: navigationCanvas,
                              border: compact
                                  ? null
                                  : BorderDirectional(
                                      end: BorderSide(color: line),
                                    ),
                            ),
                            child: _navigation(compact),
                          ),
                        if (!compact || showDetail)
                          Expanded(
                            child: Padding(
                              padding: compact
                                  ? EdgeInsets.zero
                                  : const EdgeInsets.fromLTRB(24, 24, 24, 16),
                              child: _content(compact),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );

  Widget _content(bool compact) {
    final devices = section == SettingsSection.devices;
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(section.title, style: type(24, weight: FontWeight.w700)),
        ),
        const SizedBox(height: 4),
        Text(section.caption, style: type(14, color: subtle)),
        if (devices) ...[
          const SizedBox(height: 12),
          Material(
            color: Theme.of(context).colorScheme.surface,
            shape: RoundedRectangleBorder(
              side: BorderSide(color: line),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Wrap(
                children: [
                  for (final graph in [false, true])
                    TextButton(
                      key: graph
                          ? const ValueKey('settings-topology-entry')
                          : const ValueKey('settings-device-overview'),
                      onPressed: () => setState(() => topology = graph),
                      style: TextButton.styleFrom(
                        backgroundColor: topology == graph ? tint : null,
                        foregroundColor: topology == graph ? forest : body,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        minimumSize: Size(76, compact ? 44 : 36),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(graph ? '网络拓扑' : '设备概览'),
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
    if (showTopology) {
      return LayoutBuilder(
        builder: (context, size) {
          final small =
              size.maxHeight < 460 ||
              MediaQuery.textScalerOf(context).scale(14) > 20;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (small)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    key: const ValueKey('settings-device-overview'),
                    onPressed: () => setState(() => topology = false),
                    icon: const Icon(LucideIcons.arrowLeft, size: 16),
                    label: const Text('设备概览'),
                  ),
                )
              else
                Padding(
                  padding: compact
                      ? const EdgeInsets.all(12)
                      : const EdgeInsets.only(bottom: 16),
                  child: header,
                ),
              Expanded(child: DeviceTopologyPage(state: state, embedded: true)),
            ],
          );
        },
      );
    }
    return SettingsScroll(
      key: ValueKey(section),
      title: section.title,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          compact ? 16 : 0,
          compact ? 16 : 0,
          compact ? 16 : 0,
          32,
        ),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: devices ? double.infinity : 800,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [header, ..._details()],
            ),
          ),
        ),
      ),
    );
  }

  void _localDevice() {
    if (widget.devices case final open?) {
      open(context);
      return;
    }
    showDevices(
      context,
      state.session,
      workspace: state,
      openTopology: () {
        if (mounted) setState(() => topology = true);
      },
    );
  }

  Widget _deviceIcon(IconData icon) => Container(
    width: 34,
    height: 34,
    decoration: BoxDecoration(
      color: surface,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Icon(icon, size: 18, color: forest),
  );

  Widget _resources(Snapshot view) {
    final resources = view.hasLocalModel() ? view.localModel : view.model;
    String gib(int value) =>
        value > 0 ? '${(value / 1024).toStringAsFixed(1)} GiB' : '—';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: DeviceMetrics([
        (
          label: 'CPU 架构',
          value: view.device.architecture.isEmpty
              ? '—'
              : view.device.architecture,
          color: ink,
        ),
        (label: '可用内存', value: gib(resources.memoryMib), color: ink),
        (label: '可用磁盘', value: gib(resources.diskMib), color: ink),
      ]),
    );
  }

  Widget _navigation(bool compact) {
    final items = SettingsSection.values
        .where(
          (entry) =>
              '${entry.section} ${entry.title} ${entry.terms} ${entry.caption}'
                  .toLowerCase()
                  .contains(query),
        )
        .toList();
    return ListView(
      // In a split view the iOS status bar should scroll only the detail pane.
      primary: !compact && Theme.of(context).platform == TargetPlatform.iOS
          ? false
          : null,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: TextButton.icon(
                key: const ValueKey('settings-back'),
                onPressed: () => Navigator.pop(context),
                icon: Icon(LucideIcons.arrowLeft, size: 17),
                style: TextButton.styleFrom(foregroundColor: ink),
                label: Text('返回应用', style: type(15, weight: FontWeight.w600)),
              ),
            ),
            const AppearanceToggle(),
          ],
        ),
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 12, top: 8),
          child: Semantics(
            header: true,
            child: Text('设置', style: type(22, weight: FontWeight.w700)),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: search,
          onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
          onSubmitted: (_) {
            if (items.isNotEmpty) _open(items.first);
          },
          style: type(14),
          decoration: InputDecoration(
            hintText: '搜索设置',
            filled: true,
            fillColor: Theme.of(context).colorScheme.surface,
            prefixIcon: Icon(LucideIcons.search, size: 16),
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 11,
            ),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 40,
              minHeight: 38,
            ),
            suffixIcon: query.isEmpty
                ? null
                : IconButton(
                    tooltip: '清空搜索',
                    icon: Icon(LucideIcons.x, size: 16),
                    onPressed: () {
                      search.clear();
                      setState(() => query = '');
                    },
                  ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: line),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: accent, width: 2),
            ),
          ),
        ),
        if (query.isEmpty || state.name.toLowerCase().contains(query)) ...[
          _label('个人资料'),
          _navRow(
            state.name,
            const Avatar(5, size: 24),
            section == SettingsSection.account && !compact,
            () => _open(SettingsSection.account),
            end: LucideIcons.arrowUpRight,
          ),
        ],
        for (final group in items.map((e) => e.section).toSet()) ...[
          _label(group),
          for (final item in items.where((e) => e.section == group))
            _navRow(
              item.title,
              Icon(item.icon, size: 17, color: ink),
              section == item && !compact,
              () => _open(item),
              end: compact ? LucideIcons.chevronRight : null,
            ),
        ],
        if (items.isEmpty && !state.name.toLowerCase().contains(query))
          _label('没有匹配的设置'),
      ],
    );
  }

  Widget _label(String label) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 16, 8, 4),
    child: Text(
      label,
      style: type(12, color: subtle, weight: FontWeight.w600),
    ),
  );

  Widget _navRow(
    String label,
    Widget icon,
    bool active,
    VoidCallback tap, {
    IconData? end,
  }) => Semantics(
    selected: active,
    button: true,
    child: Material(
      color: active ? navigationSelection : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: tap,
        child: Container(
          constraints: BoxConstraints(minHeight: end == null ? 36 : 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              SizedBox(width: 24, child: icon),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: type(
                    14,
                    color: active ? forest : ink,
                    weight: active ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
              if (end != null) Icon(end, size: 16, color: muted),
            ],
          ),
        ),
      ),
    ),
  );

  Future<void> _prefs(ChatPreferences value) async {
    final ok = await state.savePreferences(value);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(state.error.isEmpty ? '保存失败，请检查本机服务。' : state.error),
        ),
      );
    }
  }

  Future<void> _rename() async {
    final input = TextEditingController(text: state.name);
    final value = await panel<String>(
      context,
      '显示名称',
      Builder(
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: input,
              maxLength: 32,
              autofocus: true,
              decoration: const InputDecoration(labelText: '姓名'),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => Navigator.pop(context, input.text.trim()),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (value != null && mounted) {
      await _prefs(state.prefs.deepCopy()..displayName = value);
    }
    // The outgoing dialog may still be using its controller while animating.
    await Future<void>.delayed(const Duration(milliseconds: 350));
    input.dispose();
  }

  Future<void> _logout() async {
    if (!await confirm(
          context,
          '退出登录？',
          '本机将停止账号同步，聊天记录和已下载的模型会保留。其他设备不受影响。',
          '退出',
        ) ||
        !mounted) {
      return;
    }
    await state.flushDraft();
    if (mounted) await widget.onSignOut();
  }

  bool get _controllerOnly =>
      state.session.view?.capabilities.deviceOnly == true &&
      !state.session.supportsInference;

  Future<void> _stop() async {
    final session = state.session;
    final snapshot = session.view;
    if (snapshot == null || !session.online) return;
    final work = [
      if (session.installing) '模型安装',
      if (snapshot.busyTask != 0) '任务 #${snapshot.busyTask}',
      if (snapshot.hosts.collaboration.activeId.isNotEmpty) '设备间请求处理中',
      if (state.book.pending != 0) '正在生成的聊天回复',
    ];
    final controller = _controllerOnly;
    final hint = [
      if (controller)
        '这台设备将停止收发消息和管理其他设备。远程 Mac 的服务不会被关闭。要继续使用，请手动启动本机控制端。'
      else if (work.isEmpty)
        '停止后无法在这台设备生成回复或接收新的任务。',
      if (work.isNotEmpty)
        controller
            ? '请重新连接后核对以下工作的进度。\n${work.join('、')}'
            : '以下工作会被中断，且不会自动重试。\n${work.join('、')}',
    ].join('\n');
    final agreed = await confirm(
      context,
      controller ? '停止本机控制端？' : '停止本机服务？',
      hint,
      controller ? '确认停止' : '停止服务',
    );
    if (!agreed || !mounted) return;
    await state.flushDraft();
    await session.submit(
      Operation.STOP_HOST,
      expectedActivity: snapshot.activityId,
    );
  }

  Widget _toggle(
    String title,
    String hint,
    bool value,
    void Function(ChatPreferences, bool) apply,
  ) => SettingsRow(
    title,
    hint,
    control: Switch(
      value: value,
      onChanged: !state.ready
          ? null
          : (v) {
              final updated = state.prefs.deepCopy();
              apply(updated, v);
              _prefs(updated);
            },
    ),
  );

  Widget _agent(ChatAgent agent) => SettingsRow(
    agent.member.name,
    agent.role,
    icon: Avatar(agent.member.avatar, size: 34),
    value: agent.harnessId.isEmpty
        ? backendLabel(agent.backend)
        : '${agent.harnessId} · ACP',
    action: () {
      Navigator.pop(context);
      widget.manageAgent(agent);
    },
  );

  List<Widget> _details() {
    final session = state.session;
    final hosts = session.view?.hosts;
    final device = session.view?.device;
    final devices = state.devices;
    final manage =
        session.online && session.view?.capabilities.harnessManagement == true;
    final logout = SettingsBlock('', [
      SettingsRow(
        '退出登录',
        '仅退出这台设备，保留本机资料',
        control: TextButton(
          key: const ValueKey('sign-out'),
          onPressed: _logout,
          style: TextButton.styleFrom(
            foregroundColor: danger,
            backgroundColor: Theme.of(context).colorScheme.errorContainer,
          ),
          child: const Text('退出'),
        ),
      ),
    ]);
    switch (section) {
      case SettingsSection.account:
        return [
          SettingsBlock('详细信息', [
            SettingsRow(
              '姓名',
              '在这台设备的 OnAgents 中显示的名字',
              value: state.name,
              action: state.ready ? _rename : null,
            ),
            if (state.account.isApple)
              const SettingsRow('Apple 账户', '已通过 Apple 验证', value: '已授权')
            else if (state.account.isEmail)
              SettingsRow('邮箱', '已验证', value: state.account.name)
            else
              SettingsRow(
                'GitHub 用户名',
                '与当前账户关联的 GitHub 身份',
                value: state.account.login.isEmpty
                    ? '已授权'
                    : '@${state.account.login}',
              ),
            SettingsRow(
              '登录方式',
              '用于验证你的身份',
              value: state.account.isApple
                  ? 'Apple'
                  : state.account.isEmail
                  ? '邮箱'
                  : 'GitHub',
            ),
          ]),
          SettingsBlock('账户安全', [
            SettingsRow(
              '登录与安全',
              '查看当前设备上的登录状态',
              value: state.device,
              action: () => _open(SettingsSection.security),
            ),
          ]),
          logout,
        ];
      case SettingsSection.security:
        return [
          SettingsBlock('当前登录', [
            SettingsRow(
              state.device,
              device?.platform ?? '本机',
              icon: Icon(LucideIcons.laptop),
              value: '已登录',
              valueColor: teal,
            ),
            if (state.account.isApple)
              const SettingsRow('身份验证', '使用系统 Apple 账户授权', value: 'Apple')
            else if (state.account.isEmail)
              const SettingsRow('身份验证', '通过邮箱和密码登录', value: '邮箱')
            else
              const SettingsRow('身份验证', '由 GitHub 在系统浏览器中授权', value: 'GitHub'),
            SettingsRow(
              '执行设备',
              '账号登录与设备间授权分别管理',
              action: () => _open(SettingsSection.devices),
            ),
          ]),
          logout,
        ];
      case SettingsSection.general:
        return [
          SettingsBlock('消息输入', [
            _toggle(
              '按 Enter 换行',
              '开启后使用 Ctrl 或 ⌘ + Enter 发送消息',
              state.prefs.enterNewline,
              (p, v) => p.enterNewline = v,
            ),
            SettingsRow(
              '键盘快捷键',
              '查看发送和换行方式',
              action: () => _open(SettingsSection.shortcuts),
            ),
          ]),
        ];
      case SettingsSection.appearance:
        return [
          SettingsBlock('外观模式', [
            ListenableBuilder(
              listenable: appAppearance,
              builder: (context, _) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('颜色主题', style: type(15, weight: FontWeight.w600)),
                    const SizedBox(height: 12),
                    ThemeModeSelector(
                      value: appAppearance.mode,
                      onChanged: appAppearance.setMode,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      appAppearance.saved
                          ? '跟随系统外观，或固定使用浅色、深色'
                          : '已切换，本次设置暂未保存。请检查设备存储。',
                      style: type(
                        13,
                        color: appAppearance.saved ? subtle : danger,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ]),
          SettingsBlock('聊天和导航', [
            _toggle(
              '紧凑模式',
              '缩小成员列表和消息之间的间距',
              state.prefs.compact,
              (p, v) => p.compact = v,
            ),
            _toggle(
              '大号文字',
              '放大消息内容和输入框文字',
              state.prefs.largeText,
              (p, v) => p.largeText = v,
            ),
          ]),
        ];
      case SettingsSection.notifications:
        return [
          SettingsBlock('未读消息', [
            _toggle(
              '显示未读角标',
              '离开会话后有新回复时，在左侧显示数量',
              !state.prefs.hideBadges,
              (p, v) => p.hideBadges = !v,
            ),
          ]),
          NotificationSettings(state: state),
        ];
      case SettingsSection.updates:
        return [
          UpdatePane(
            onInstallNow: (service) async {
              await state.flushDraft();
              final lifecycle = AppUpdates.overrideInstance;
              if (lifecycle != null && identical(lifecycle.service, service)) {
                return lifecycle.installNow(flushDraft: state.flushDraft);
              }
              return service.installNow(
                flushDraft: state.flushDraft,
                stopHost: state.session.online
                    ? () async {
                        await state.session.submit(
                          Operation.STOP_HOST,
                          expectedActivity:
                              state.session.view?.activityId ?? '',
                        );
                        return true;
                      }
                    : null,
              );
            },
          ),
        ];
      case SettingsSection.shortcuts:
        return [
          SettingsBlock('聊天', [
            SettingsRow(
              '发送消息',
              '在输入框中使用',
              value: state.prefs.enterNewline ? 'Ctrl / ⌘ + Enter' : 'Enter',
            ),
            const SettingsRow('插入换行', '继续编辑当前消息', value: 'Shift + Enter'),
            SettingsRow(
              '更改 Enter 键行为',
              '前往常规设置',
              action: () => _open(SettingsSection.general),
            ),
          ]),
        ];
      case SettingsSection.devices:
        final controller = _controllerOnly;
        final system = [
          if (device?.platform.isNotEmpty == true) device!.platform,
          if (device?.architecture.isNotEmpty == true) device!.architecture,
        ].join(' · ');
        return [
          SettingsBlock(
            '这台设备',
            [
              SettingsRow(
                state.device,
                system,
                compact: true,
                key: const ValueKey('local-device'),
                icon: _deviceIcon(LucideIcons.laptop),
                action: session.online && session.view?.hasDevice() == true
                    ? _localDevice
                    : null,
              ),
              if (!controller &&
                  session.online &&
                  (session.view?.hasModel() == true ||
                      session.view?.hasLocalModel() == true))
                _resources(session.view!),
              if (!controller)
                SettingsRow(
                  '本机 Harness',
                  manage && session.supportsInference
                      ? '${state.book.harnessCount == 0 ? 1 : state.book.harnessCount} 个服务 · ${state.book.agents.length} 个智能体'
                      : session.embedded
                      ? '随应用进入前台，独立进程运行'
                      : '关闭窗口后服务仍可运行',
                  compact: true,
                  key: const ValueKey('local-harnesses'),
                  icon: _deviceIcon(LucideIcons.serverCog),
                  action: manage && session.supportsInference
                      ? () => showHarnessManager(context, state)
                      : null,
                  value: state.localStatus,
                  valueColor: session.online ? teal : amber,
                ),
              AcpDetails(
                service: session.online && session.view?.hasAcp() == true
                    ? session.view!.acp
                    : null,
                controller: controller,
              ),
            ],
            action: controller
                ? Text(
                    state.localStatus,
                    style: type(13, color: session.online ? teal : amber),
                  )
                : null,
          ),
          SettingsBlock(
            '已关联设备',
            [
              if (state.directoryPaused)
                const SettingsRow(
                  '正在重连',
                  '本机对话和草稿仍可用，恢复后需手动发送。',
                  compact: true,
                ),
              if (devices.isEmpty &&
                  (!state.hasDirectory || state.directoryReady))
                const SettingsRow('暂无其他设备', '连接后，开放的智能体会按设备出现在左栏。'),
              for (final other in devices)
                SettingsRow(
                  other.peer == null
                      ? state.accountDeviceLabel(other.account)
                      : other.name,
                  manage && other.accountOnline && other.peer == null
                      ? [
                          if (other.platform.isNotEmpty) other.platform,
                          '${other.agents.length} 个智能体',
                        ].join(' · ')
                      : other.details,
                  compact: true,
                  key: ValueKey('settings-host-${other.id}'),
                  icon: _deviceIcon(LucideIcons.monitor),
                  control:
                      other.account != null &&
                          (manage || canNameDevice(state, other.account!))
                      ? Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              other.status,
                              style: type(
                                14,
                                color: other.busy
                                    ? amber
                                    : other.online
                                    ? teal
                                    : subtle,
                              ),
                            ),
                            if (manage)
                              IconButton(
                                key: ValueKey('manage-host-${other.id}'),
                                tooltip: 'Harness 与智能体',
                                onPressed: () => showHarnessManager(
                                  context,
                                  state,
                                  other.account!,
                                ),
                                icon: Icon(
                                  LucideIcons.serverCog,
                                  semanticLabel:
                                      '${state.accountDeviceLabel(other.account!)} · ${other.status}',
                                  size: 17,
                                ),
                              ),
                            if (canNameDevice(state, other.account!))
                              IconButton(
                                tooltip: '修改设备名称',
                                onPressed: () => editDeviceName(
                                  context,
                                  state,
                                  other.account!,
                                ),
                                icon: Icon(
                                  LucideIcons.pencil,
                                  size: 16,
                                  semanticLabel: state.accountDeviceLabel(
                                    other.account!,
                                  ),
                                ),
                              ),
                          ],
                        )
                      : null,
                  value: other.status,
                  action: other.account != null
                      ? () => showHostStatus(context, state, other.account!)
                      : null,
                  valueColor: other.busy
                      ? amber
                      : other.online
                      ? teal
                      : subtle,
                ),
              if (!session.embedded)
                SettingsRow(
                  '管理设备',
                  '暂停、恢复或删除已有直连设备',
                  action: session.online ? _localDevice : null,
                ),
            ],
            action: state.hasDirectory
                ? Text(
                    !state.online
                        ? '未连接'
                        : state.directoryReady
                        ? '已同步'
                        : state.directoryPaused
                        ? '重连中'
                        : '同步中',
                    style: type(13, color: state.directoryReady ? teal : amber),
                  )
                : null,
          ),
          if (controller && session.online)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: session.sending ? null : _stop,
                child: Text('停止本机控制端', style: TextStyle(color: danger)),
              ),
            )
          else
            SettingsBlock(controller ? '本机控制端' : '服务操作', [
              if (session.online)
                SettingsRow(
                  '停止本机服务',
                  '正在执行的工作会中断',
                  control: TextButton(
                    onPressed: session.sending ? null : _stop,
                    child: Text('停止', style: TextStyle(color: danger)),
                  ),
                )
              else
                SettingsRow(
                  controller ? '启动本机控制端' : '启动本机服务',
                  session.error,
                  control: FilledButton(
                    onPressed: session.connecting
                        ? null
                        : () => session.connect(
                            restart: session.embedded && session.stopped,
                          ),
                    child: const Text('启动'),
                  ),
                ),
            ]),
        ];
      case SettingsSection.models:
        return [
          ModelOverview(state: state, agentRow: _agent, draft: modelDraft),
        ];
      case SettingsSection.agents:
        Widget remoteAgents(AccountDevice peer) {
          // Only a live account route can be managed. A direct pairing
          // with the same host has a separate permission scope.
          final route = devices
              .where((d) => d.account?.id == peer.id && d.id == peer.hostId)
              .firstOrNull;
          final available =
              manage && peer.platform != 'iOS' && route?.accountOnline == true;
          final status = route?.syncPending == true
              ? '待同步'
              : route?.sleepReported == true
              ? '休眠'
              : '离线';
          return SettingsBlock(
            state.accountDeviceLabel(peer),
            [
              for (final agent in peer.agents)
                SettingsRow(
                  agent.name,
                  agentSuffix(
                    agent.id,
                    peer.agents
                        .where((other) => other.name == agent.name)
                        .map((other) => other.id),
                  ),
                  compact: true,
                  icon: Avatar(agent.avatar, size: 34),
                ),
            ],
            action: available
                ? TextButton(
                    key: ValueKey('manage-agent-host-${peer.id}'),
                    onPressed: () => showHarnessManager(context, state, peer),
                    child: Text(
                      '管理',
                      semanticsLabel: '管理 ${state.accountDeviceLabel(peer)}',
                    ),
                  )
                : Text(
                    route == null || route.accountOnline
                        ? '只读'
                        : '$status · 只读',
                    style: type(13, color: subtle),
                  ),
          );
        }

        return [
          SettingsBlock('本机智能体', [
            if (state.controlsOtherHosts)
              const SettingsRow('在其他设备上运行', '本机保存资料和草稿。请选择在线设备上的智能体进行对话。')
            else if (state.book.agents.isEmpty)
              const SettingsRow('暂无智能体', '返回工作台，在 Agents 旁点击加号添加。'),
            for (final agent in state.book.agents) _agent(agent),
          ]),
          for (final device in state.accountDevices)
            if (device.agents.isNotEmpty) remoteAgents(device),
          SettingsBlock('群组', [
            if (state.book.groups.isEmpty)
              const SettingsRow('暂无群组', '从工作台的 Groups 创建群组。'),
            for (final group in state.book.groups)
              SettingsRow(
                group.name,
                '${state.groupOrigin(group)} · 负责人 ${state.findAgent(group.lead)?.member.name ?? '已离线'}',
                value: '${group.agentIds.length} 位成员',
                action: !state.mayEditGroup(group)
                    ? null
                    : () {
                        Navigator.pop(context);
                        widget.manageGroup(group);
                      },
              ),
          ]),
        ];
      case SettingsSection.permissions:
        return [
          SettingsBlock('任务数据与隐私', [TaskSyncSettings(state)]),
          SettingsBlock('授权范围', [
            const SettingsRow(
              '私聊和群聊',
              '普通聊天默认不读取文件；成员开启基础工具后，可按下方授权读取或写入文件。',
              value: '按成员授权',
            ),
            SettingsRow(
              '模型与推理',
              '使用兼容接口时，消息和近期上下文会发送给所选服务。',
              action: () => _open(SettingsSection.models),
            ),
            if (hosts?.hasCollaboration() == true && session.online)
              SettingsRow(
                '对其他设备开放',
                '只开放你选择的本机成员。执行和回传需要分别确认。',
                action: () => manageAgents(context, session),
              ),
          ]),
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: ToolPermissionSettings(controller: state),
          ),
        ];
      case SettingsSection.sync:
        return [
          if (widget.state.session.view?.capabilities.accountBackup == true)
            SettingsBlock('加密备份', [
              SettingsRow(
                '备份与恢复',
                '保存本账号已发布的聊天、成员和成果版本，在新设备恢复只读档案。',
                value: '管理',
                action: () => openArchives(context, state.client),
              ),
            ]),
          SettingsBlock('工作台', [
            if (state.book.hasChatResume()) ...[
              const SettingsRow(
                '会话接续',
                '同账号已核验的设备可恢复已有会话的选中对象和阅读位置。私聊正文保存在原设备。',
              ),
              SettingsRow(
                '未发送草稿',
                '双方都允许时，将已有会话的草稿加密同步到你的同账号设备。草稿不会提交给成员或模型。',
                control: Switch(
                  value: state.book.chatResume.draftsEnabled,
                  onChanged: !state.ready
                      ? null
                      : (allow) async {
                          if (allow &&
                              !await confirm(
                                context,
                                '允许同步未发送草稿？',
                                '本机草稿可在你同账号下同样开启此项的设备上查看和继续编辑。关闭后停止传输，已收到的本地草稿保留。',
                                '允许',
                              )) {
                            return;
                          }
                          await state.changeResume(
                            ResumeEdit(operation: 'drafts', allowDrafts: allow),
                            thread: '',
                          );
                        },
                ),
              ),
            ] else
              const SettingsRow(
                '草稿和聊天记录',
                '按账户和会话保存在本机。退出登录后仍保留，未发送的草稿不会自动投递。',
                value: '本机保存',
              ),
            SettingsRow(
              '远端私聊',
              '在线时实时转发，离线只在发送设备排队，5 分钟后超时。执行端保留最近八轮已完成的问答。',
              value: '端到端加密',
            ),
            SettingsRow(
              '设备运行状态',
              '授权后的 5 分钟内，指定设备可查看默认模型、推理能力和当前工作类型。任务正文和密钥不会随状态发送。',
              value: '临时共享',
            ),
            SettingsRow(
              '跨设备编辑',
              '所属设备开启授权后，其他同账号设备可读取或修改名称和回复风格。行为指令和模型配置留在所属设备。',
              value: '默认关闭',
            ),
            SettingsRow(
              '跨设备群组',
              '群消息和已确认共享的资料只发给群成员设备。私聊记录不会放进群聊上下文，服务器不保存离线消息。',
              value: '端到端加密',
            ),
            SettingsRow('已配对设备', '开放成员后可向对方提交任务，由对方确认执行和回传。', value: '设备直连'),
          ]),
          const SettingsBlock('账号与服务', [
            SettingsRow(
              '同账号目录',
              '同账号同步设备名称、系统版本、架构、桌面用户名、连接信息和开放的智能体名称。关闭成员可见性会将其从目录移除，保留既有记录。',
              value: '同账号可见',
            ),
            SettingsRow(
              '模型调用',
              '本地模型在执行设备上处理。使用模型接口时，指令、上下文和获准的资料摘录可能发送给所选服务。',
              value: '按模型设置',
            ),
          ]),
        ];
      case SettingsSection.storage:
        final mib = session.view?.model.diskMib ?? 0;
        return [
          SettingsBlock('本机资料', [
            SettingsRow(
              '可用磁盘空间',
              state.device,
              value: mib > 0
                  ? '${(mib / 1024).toStringAsFixed(1)} GiB'
                  : '暂不可用',
            ),
            SettingsRow(
              '本机会话',
              '智能体与群组分别保存消息和草稿',
              value: '${state.book.agents.length + state.book.groups.length} 个',
            ),
            SettingsRow(
              '任务记录',
              '保存在本机工作台',
              value: '${session.view?.total ?? 0} 条',
            ),
            SettingsRow(
              '本地模型',
              '查看安装状态和模型大小',
              action: () => _open(SettingsSection.models),
            ),
            AboutRow(embedded: session.embedded),
            SettingsRow(
              '版本与更新',
              '检查新版本、配置后台预下载与退出时自动安装',
              action: () => _open(SettingsSection.updates),
            ),
          ]),
          SettingsBlock('故障排查', [
            SettingsRow(
              '诊断报告',
              '预览并导出本机连接和错误状态',
              action: () => showDiagnostics(
                context,
                DiagnosticReport.capture(
                  session,
                  directory: state.directoryPaused
                      ? DirectoryHealth.paused
                      : state.directoryReady
                      ? DirectoryHealth.connected
                      : state.hasDirectory
                      ? DirectoryHealth.reconnecting
                      : DirectoryHealth.unknown,
                  conversationFailed: state.error.isNotEmpty,
                ),
              ),
            ),
          ]),
        ];
    }
  }
}
