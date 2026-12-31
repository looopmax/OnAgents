import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/settings/settings_page.dart';
import 'package:onagents/workspace/controller.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';

class _Port implements LocalTransport {
  final commands = <HarnessCommand>[];

  @override
  Future<void> start() async {}

  @override
  Future<Reply> request(Command command) async {
    commands.add(command.harness);
    return Reply(
      version: protocolVersion,
      harness: HarnessDirectory(
        state: HarnessState.HARNESS_DENIED,
        requestId: command.commandId,
      ),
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
