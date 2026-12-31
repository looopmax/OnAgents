import 'dart:typed_data';
import 'dart:ui' show Tristate, SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/settings/harness_manager.dart';
import 'package:onagents/settings/settings_page.dart';
import 'package:onagents/workspace/controller.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';

class _Port implements LocalTransport {
  HarnessDirectory? directory;
  final commands = <HarnessCommand>[];

  @override
  Future<void> start() async {}

  @override
  Future<Reply> request(Command command) async {
    commands.add(command.harness);
    return Reply(
      version: protocolVersion,
      harness: directory == null
          ? HarnessDirectory(
              state: HarnessState.HARNESS_DENIED,
              requestId: command.commandId,
            )
          : (directory!..requestId = command.commandId),
    );
  }
}

class _Workspace extends WorkspaceController {
  _Workspace(LocalSession session, this.accountDevices)
    : super(session, const GitHubAccount('test-owner', '测试', 'owner'));

  @override
  final List<AccountDevice> accountDevices;
  @override
  bool directoryReady = true;
}

AccountDevice _mac(String id, String pin) => AccountDevice(
  id: id,
  hostId: pin * 64,
  name: '书房 Mac',
  platform: 'macOS',
  online: true,
  agents: [
    for (final index in ['a', 'b'])
      AccountAgent(id: '${id}x$index', deviceId: id, name: '审阅'),
  ],
);

void main() {
  testWidgets('同名智能体共享八位前缀时仍能按菜单选择，创建按钮标明服务', (t) async {
    final port = _Port()
      ..directory = HarnessDirectory(
        state: HarnessState.HARNESS_READY,
        revision: 1,
        seconds: 120,
        grant: 'approved',
        entries: [
          for (final id in ['onagents', 'claude'])
            HarnessEntry(
              id: id,
              enabled: true,
              available: true,
              service: AcpService(protocolVersion: 1),
            ),
        ],
        agents: [
          for (final id in ['reviewer1', 'reviewer2'])
            ManagedAgent(
              id: id,
              name: '审阅',
              harnessId: 'onagents',
              editable: true,
              listed: true,
            ),
        ],
      );
    final session = LocalSession(port);
    addTearDown(session.dispose);
    final peer = _mac('aaaaaa1', 'a');
    final state = _Workspace(session, [peer]);
    addTearDown(state.dispose);
    session.online = true;
    session.view = Snapshot(
      capabilities: HostCapabilities(
        conversations: true,
        harnessManagement: true,
      ),
    );
    await t.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
    );
    t.view.physicalSize = const Size(320, 812);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(t.view.reset);
    await t.pumpAndSettle();
    showHarnessManager(t.element(find.byType(Scaffold)), state, peer);
    await t.pumpAndSettle();
    for (final id in ['reviewer1', 'reviewer2']) {
      expect(find.text('#$id'), findsOneWidget);
      expect(
        t
            .getSemantics(
              find.descendant(
                of: find.byKey(ValueKey('agent-menu-$id')),
                matching: find.byType(IconButton),
              ),
            )
            .tooltip,
        contains('#$id'),
      );
    }
    expect(
      t.getSemantics(find.byKey(const ValueKey('create-agent-claude'))).tooltip,
      contains('Claude Code'),
    );
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('iPad 双栏大字下详情语义翻页和状态栏回顶保持左侧位置', (t) async {
    t.view.physicalSize = const Size(1024, 792);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(t.view.reset);
    final session = LocalSession(_Port());
    addTearDown(session.dispose);
    final state = _Workspace(session, [
      for (final pin in ['a', 'b', 'c', 'd', 'e', 'f']) _mac('mac-$pin', pin),
    ]);
    addTearDown(state.dispose);
    session.online = true;
    session.view = Snapshot(
      capabilities: HostCapabilities(
        conversations: true,
        harnessManagement: true,
      ),
    );
    await t.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            padding: const EdgeInsets.only(top: 24),
            viewPadding: const EdgeInsets.only(top: 24),
          ),
          child: child!,
        ),
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: SettingsPage(
          state: state,
          initial: SettingsSection.devices,
          onSignOut: () async {},
          devices: (_) {},
          manageAgent: (_) {},
          manageGroup: (_) {},
        ),
      ),
    );
    await t.pumpAndSettle();
    ScrollPosition position(Finder parent) => t
        .state<ScrollableState>(
          find.descendant(of: parent, matching: find.byType(Scrollable)).first,
        )
        .position;
    final nav = position(find.byType(ListView));
    final detail = position(
      find.byKey(const ValueKey(SettingsSection.devices)),
    );
    expect(nav.maxScrollExtent, greaterThan(100));
    expect(detail.maxScrollExtent, greaterThan(100));
    await t.drag(find.byType(ListView), const Offset(0, -140));
    await t.pumpAndSettle();
    final navOffset = nav.pixels;
    expect(navOffset, greaterThan(0));
    expect(detail.pixels, 0);
    final region = t.getSemantics(find.bySemanticsLabel('设备与 Harness，设置详情'));
    region.owner!.performAction(region.id, SemanticsAction.scrollUp);
    await t.pumpAndSettle();
    expect(detail.pixels, greaterThan(0));
    expect(nav.pixels, navOffset);
    t.state<ScaffoldState>(find.byType(Scaffold)).handleStatusBarTap();
    await t.pumpAndSettle();
    expect(detail.pixels, 0);
    expect(nav.pixels, navOffset);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('设备页同名主机的管理与改名可单独聚焦，离线时保留状态', (t) async {
    t.view.physicalSize = const Size(320, 812);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(t.view.reset);
    final port = _Port();
    final session = LocalSession(port);
    addTearDown(session.dispose);
    final first = _mac('aaaaaa1', 'a');
    final second = _mac('aaaaaa2', 'b');
    final state = _Workspace(session, [first, second]);
    addTearDown(state.dispose);
    session.online = true;
    session.view = Snapshot(
      capabilities: HostCapabilities(
        harnessManagement: true,
        deviceNaming: true,
        hostInspection: true,
      ),
    );
    await t.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: SettingsPage(
          state: state,
          initial: SettingsSection.devices,
          onSignOut: () async {},
          devices: (_) {},
          manageAgent: (_) {},
          manageGroup: (_) {},
        ),
      ),
    );
    await t.pumpAndSettle();
    final view = find.byKey(const ValueKey(SettingsSection.devices));
    final scroll = t.getSemantics(find.bySemanticsLabel('设备与 Harness，设置详情'));
    final position = t
        .state<ScrollableState>(
          find.descendant(of: view, matching: find.byType(Scrollable)).first,
        )
        .position;
    expect(scroll.label, '设备与 Harness，设置详情');
    expect(scroll.scrollExtentMin, 0);
    expect(scroll.scrollExtentMax, position.maxScrollExtent);
    expect(scroll.flagsCollection.hasImplicitScrolling, isTrue);
    Future<void> perform(SemanticsAction action, [Object? value]) async {
      expect(scroll.getSemanticsData().hasAction(action), isTrue);
      scroll.owner!.performAction(scroll.id, action, value);
      await t.pumpAndSettle();
      expect(scroll.scrollPosition, position.pixels);
    }

    await perform(SemanticsAction.scrollUp);
    expect(position.pixels, greaterThan(0));
    await perform(SemanticsAction.scrollDown);
    expect(position.pixels, 0);
    await perform(
      SemanticsAction.scrollToOffset,
      Float64List.fromList([0, 80]),
    );
    expect(position.pixels, 80);
    for (final peer in [first, second]) {
      final row = find.byKey(ValueKey('settings-host-${peer.hostId}'));
      final manage = find.byKey(ValueKey('manage-host-${peer.hostId}'));
      final rename = find.descendant(
        of: row,
        matching: find.byTooltip('修改设备名称'),
      );
      await t.ensureVisible(manage);
      await t.pumpAndSettle();
      for (final button in [manage, rename]) {
        expect(button.hitTestable(), findsOneWidget);
        final node = t.getSemantics(button);
        expect(node.label, contains('书房 Mac · ${peer.id}'));
        expect(node.tooltip, button == manage ? 'Harness 与智能体' : '修改设备名称');
        expect(node.flagsCollection.isFocused, isNot(Tristate.none));
      }
      expect(t.getSemantics(manage).id, isNot(t.getSemantics(rename).id));
    }
    second.online = false;
    state.notifyListeners();
    await t.pumpAndSettle();
    expect(find.text('离线'), findsWidgets);
    expect(find.byTooltip('修改设备名称'), findsOneWidget);
    final offline = find.byKey(ValueKey('manage-host-${second.hostId}'));
    expect(t.getSemantics(offline).label, contains('书房 Mac · aaaaaa2 · 离线'));
    expect(port.commands, isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('管理同名设备只查询选中身份，未获授权时保留只读边界', (t) async {
    t.view.physicalSize = const Size(320, 812);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(t.view.reset);
    final port = _Port();
    final session = LocalSession(port);
    addTearDown(session.dispose);
    final first = _mac('aaaaaa1', 'a');
    final second = _mac('aaaaaa2', 'b');
    final state = _Workspace(session, [first, second]);
    addTearDown(state.dispose);
    session.online = true;
    session.view = Snapshot(
      capabilities: HostCapabilities(conversations: true),
    );
    await t.pumpWidget(
      MaterialApp(
        home: SettingsPage(
          state: state,
          initial: SettingsSection.agents,
          onSignOut: () async {},
          devices: (_) {},
          manageAgent: (_) {},
          manageGroup: (_) {},
        ),
      ),
    );
    await t.pumpAndSettle();
    final manage = find.text('管理');
    expect(manage, findsNothing);
    expect(find.text('只读'), findsNWidgets(2));
    expect(find.text('书房 Mac · aaaaaa1'), findsOneWidget);
    expect(find.text('书房 Mac · aaaaaa2'), findsOneWidget);
    expect(find.text('#aaaaaa1xa'), findsOneWidget);
    Future<void> refresh() async {
      state.notifyListeners();
      await t.pumpAndSettle();
    }

    session.view!.capabilities.harnessManagement = true;
    state.directoryReady = false;
    await refresh();
    expect(manage, findsNothing);
    state.directoryReady = true;
    first.online = false;
    second.platform = 'iOS';
    await refresh();
    expect(manage, findsNothing);
    expect(find.text('离线 · 只读'), findsOneWidget);
    expect(port.commands, isEmpty);
    second.platform = 'macOS';
    await refresh();
    expect(manage, findsOneWidget);
    await t.ensureVisible(manage);
    await t.pumpAndSettle();
    expect(t.getSemantics(manage).label, contains('书房 Mac · aaaaaa2'));
    await t.tap(manage);
    await t.pumpAndSettle();
    final query = port.commands.single;
    expect(query.action, HarnessAction.HARNESS_LIST);
    expect(query.deviceId, second.id);
    expect(query.hostId, second.hostId);
    expect(find.textContaining('无管理权限'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
