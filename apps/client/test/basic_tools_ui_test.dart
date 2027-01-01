import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/settings/settings_page.dart';
import 'package:onagents/workspace/agent_editor.dart';
import 'package:onagents/workspace/controller.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart' show GitHubAccount;

class _ToolsLink implements LocalTransport {
  bool supportsAgentTools = true;
  bool supportsToolApproval = true;
  DeviceToolPermission devicePermission = DeviceToolPermission();
  final policies = <String, AgentToolPolicy>{};
  final toolCommands = <ConversationCommand>[];

  ChatAgent localAgent() => ChatAgent(
    id: 'one',
    revision: 1,
    member: Member(name: '阿墨', instructions: '整理对话'),
    role: '编辑',
    style: 'auto',
  );

  Snapshot snapshot() => Snapshot(
    device: DeviceProfile(name: '书房 Mac', platform: 'macOS'),
    capabilities: HostCapabilities(
      deviceOnly: true,
      inference: true,
      modelManagement: true,
      conversations: true,
    ),
    model: Model(engine: true, stage: InstallStage.READY, name: '本机模型'),
  );

  ConversationView viewFor(String thread) => ConversationView(
    thread: thread,
    agents: [localAgent()],
    groups: [
      ChatGroup(id: 'g1', name: '项目组', agentIds: ['one']),
    ],
    messages: thread.isEmpty
        ? <ChatMessage>[]
        : [ChatMessage(sequence: 1, text: '保留的消息', author: 'owner')],
    supportsAgentTools: supportsAgentTools,
    supportsToolApproval: supportsToolApproval,
    toolPolicy: policies[thread]?.deepCopy(),
    toolPermission: devicePermission.deepCopy(),
    accountDirectory: AccountDirectory(
      ready: true,
      localDeviceId: 'dev-local',
      devices: [
        AccountDevice(id: 'dev-local', name: '本机书房', online: true),
        AccountDevice(id: 'dev-peer', name: '云端工作站', online: true),
        AccountDevice(id: 'dev-offline', name: '离线电脑', online: false),
      ],
    ),
  );

  @override
  Future<void> start() async {}

  @override
  Future<Reply> request(Command c) async {
    if (c.operation == Operation.SYNC) {
      return Reply(version: protocolVersion, snapshot: snapshot());
    }
    if (c.operation != Operation.CONVERSATION) {
      throw StateError('unexpected operation ${c.operation}');
    }
    final cmd = c.conversation;
    switch (cmd.action) {
      case ConversationAction.SAVE_AGENT_TOOL_POLICY:
        policies[cmd.thread] = cmd.toolPolicy.deepCopy();
        supportsAgentTools = true;
        toolCommands.add(cmd.deepCopy());
        return Reply(
          version: protocolVersion,
          conversation: viewFor(cmd.thread),
        );
      case ConversationAction.SET_DEVICE_TOOL_PERMISSION:
        devicePermission = cmd.toolPermission.deepCopy();
        toolCommands.add(cmd.deepCopy());
        return Reply(
          version: protocolVersion,
          conversation: ConversationView(
            thread: '',
            toolPermission: devicePermission.deepCopy(),
            supportsAgentTools: supportsAgentTools,
          ),
        );
      default:
        return Reply(
          version: protocolVersion,
          conversation: viewFor(cmd.thread),
        );
    }
  }
}

Future<WorkspaceController> _readyController(
  WidgetTester t,
  _ToolsLink link, {
  String thread = 'agent/one',
}) async {
  final session = LocalSession(link);
  addTearDown(session.dispose);
  session.online = true;
  session.view = link.snapshot();
  final controller = WorkspaceController(
    session,
    const GitHubAccount('owner', '测试用户', 'owner'),
  );
  await controller.select(thread, publish: false);
  expect(controller.ready, isTrue);
  return controller;
}

Future<void> _tapVisible(WidgetTester t, Finder finder) async {
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
  await t.tap(finder);
  await t.pumpAndSettle();
}

Widget _editorHost(WorkspaceController controller, ChatAgent? source) =>
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.centerRight,
          child: SizedBox(
            width: 430,
            child: AgentEditor(
              state: controller,
              source: source,
              close: () {},
              models: () {},
              saved: () {},
            ),
          ),
        ),
      ),
    );

void main() {
  testWidgets(
    'local agent tools default to automatic reads and save optional grants',
    (t) async {
      t.view.physicalSize = const Size(1100, 950);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final link = _ToolsLink();
      final controller = await _readyController(t, link);
      final source = controller.agent!;

      await t.pumpWidget(_editorHost(controller, source));
      await t.pumpAndSettle();

      final enabledKey = const ValueKey('agent-tools-enabled');
      final shellKey = const ValueKey('agent-tools-shell');
      final writeKey = const ValueKey('agent-tools-write');
      expect(find.text('基础工具'), findsOneWidget);
      expect(t.widget<SwitchListTile>(find.byKey(enabledKey)).value, isTrue);
      expect(
        t
            .widget<SegmentedButton<AgentToolMode>>(
              find.byKey(const ValueKey('agent-tools-mode')),
            )
            .selected,
        {AgentToolMode.AUTO},
      );
      expect(t.widget<SwitchListTile>(find.byKey(shellKey)).value, isFalse);
      expect(t.widget<SwitchListTile>(find.byKey(writeKey)).value, isFalse);
      expect(find.textContaining('手填路径不会授予沙箱访问权限'), findsOneWidget);
      expect(link.toolCommands, isEmpty);
      await _tapVisible(t, find.byKey(shellKey));
      await _tapVisible(t, find.byKey(writeKey));
      await t.enterText(
        find.byKey(const ValueKey('agent-tools-root')),
        '  /tmp/agent-work  ',
      );
      await t.pump();

      await _tapVisible(t, find.byKey(const ValueKey('agent-tools-target')));
      expect(find.text('当前模型所在设备（默认）'), findsWidgets);
      expect(find.text('云端工作站'), findsWidgets);
      expect(find.text('离线电脑'), findsNothing);
      await t.tap(find.text('云端工作站').last);
      await t.pumpAndSettle();

      await _tapVisible(t, find.byKey(const ValueKey('save-agent-tools')));

      expect(link.toolCommands, hasLength(1));
      final cmd = link.toolCommands.single;
      expect(cmd.action, ConversationAction.SAVE_AGENT_TOOL_POLICY);
      expect(cmd.thread, 'agent/one');
      expect(cmd.toolPolicy.enabled, isTrue);
      expect(cmd.toolPolicy.mode, AgentToolMode.AUTO);
      expect(cmd.toolPolicy.allowShell, isTrue);
      expect(cmd.toolPolicy.allowWrite, isTrue);
      expect(cmd.toolPolicy.rootDir, '/tmp/agent-work');
      expect(cmd.toolPolicy.targetDeviceId, 'dev-peer');
      expect(controller.toolPolicy?.enabled, isTrue);
      expect(controller.toolPolicy?.rootDir, '/tmp/agent-work');
      expect(controller.selected, 'agent/one');
      expect(find.text('已保存基础工具设置'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    },
  );

  testWidgets(
    'explicit opt-out survives opening settings and each mode saves its own permissions',
    (t) async {
      final link = _ToolsLink();
      link.policies['agent/one'] = AgentToolPolicy(
        enabled: false,
        mode: AgentToolMode.ASK,
      );
      final controller = await _readyController(t, link);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 300,
                child: AgentToolsCard(state: controller),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final enabled = find.byKey(const ValueKey('agent-tools-enabled'));
      final save = find.byKey(const ValueKey('save-agent-tools'));
      expect(t.widget<SwitchListTile>(enabled).value, isFalse);
      expect(find.text('完全授权'), findsNothing);
      await _tapVisible(t, enabled);
      expect(find.textContaining('等待你决定'), findsOneWidget);
      expect(link.toolCommands, isEmpty);
      await _tapVisible(t, save);
      expect(link.toolCommands.single.toolPolicy.mode, AgentToolMode.ASK);
      expect(link.toolCommands.single.toolPolicy.enabled, isTrue);
      await _tapVisible(t, find.text('完全授权'));
      expect(find.textContaining('不再逐次询问'), findsOneWidget);
      expect(link.toolCommands, hasLength(1));
      await _tapVisible(t, save);
      final full = link.toolCommands.last.toolPolicy;
      expect(full.mode, AgentToolMode.FULL);
      expect(full.allowShell && full.allowWrite, isTrue);
      await _tapVisible(t, find.text('自主授权'));
      await _tapVisible(t, save);
      final auto = link.toolCommands.last.toolPolicy;
      expect(auto.mode, AgentToolMode.AUTO);
      expect(auto.allowShell || auto.allowWrite, isFalse);
      await _tapVisible(t, find.byKey(const ValueKey('agent-tools-shell')));
      await _tapVisible(t, find.text('询问'));
      await _tapVisible(t, save);
      final ask = link.toolCommands.last.toolPolicy;
      expect(ask.mode, AgentToolMode.ASK);
      expect(ask.allowShell || ask.allowWrite, isFalse);
      await _tapVisible(t, enabled);
      await _tapVisible(t, save);
      expect(link.toolCommands.last.toolPolicy.enabled, isFalse);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    },
  );

  testWidgets('macOS bookmark only accompanies a selected local directory', (
    t,
  ) async {
    final link = _ToolsLink();
    final controller = await _readyController(t, link);
    final selected = <String>[];
    var path = '/tmp/chosen';
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 300,
              child: AgentToolsCard(
                state: controller,
                chooseDirectory: () async => path,
                bookmark: (value) async {
                  selected.add(value);
                  if (value == '/tmp/invalid') throw const FormatException();
                  return [1, 2, 3];
                },
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final choose = find.text('选择目录');
    final input = find.byKey(const ValueKey('agent-tools-root'));
    final save = find.byKey(const ValueKey('save-agent-tools'));
    await _tapVisible(t, choose);
    expect(link.toolCommands, isEmpty);
    expect(t.widget<TextField>(input).controller!.text, path);
    await _tapVisible(t, save);
    expect(link.toolCommands.single.agentDirectoryBookmark, [1, 2, 3]);
    expect(link.toolCommands.single.toolPolicy.rootDir, path);
    await _tapVisible(t, choose);
    await t.enterText(input, '/tmp/manual');
    await t.pumpAndSettle();
    await _tapVisible(t, save);
    expect(link.toolCommands.last.agentDirectoryBookmark, isEmpty);
    expect(link.toolCommands.last.toolPolicy.rootDir, '/tmp/manual');
    expect(selected, [path, path]);
    path = '/tmp/invalid';
    await _tapVisible(t, choose);
    expect(find.textContaining('无法获取目录权限'), findsOneWidget);
    expect(t.widget<TextField>(input).controller!.text, '/tmp/manual');
    path = '/tmp/chosen';
    await _tapVisible(t, choose);
    await _tapVisible(t, find.byKey(const ValueKey('agent-tools-target')));
    await t.tap(find.text('云端工作站').last);
    await t.pumpAndSettle();
    expect(choose, findsNothing);
    await _tapVisible(t, save);
    expect(link.toolCommands.last.agentDirectoryBookmark, isEmpty);
    expect(link.toolCommands.last.toolPolicy.targetDeviceId, 'dev-peer');
    await t.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets(
    'legacy host cannot be sent an approval mode it does not enforce',
    (t) async {
      final link = _ToolsLink()..supportsToolApproval = false;
      final controller = await _readyController(t, link);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AgentToolsCard(state: controller)),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('请升级 Host'), findsOneWidget);
      expect(find.byKey(const ValueKey('save-agent-tools')), findsNothing);
      expect(link.toolCommands, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    },
  );

  testWidgets(
    'agent tools card hidden without support or local agent and keeps offline target',
    (t) async {
      t.view.physicalSize = const Size(1100, 950);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final link = _ToolsLink()..supportsAgentTools = false;
      final controller = await _readyController(t, link);

      await t.pumpWidget(_editorHost(controller, controller.agent));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('agent-tools-enabled')), findsNothing);

      link.supportsAgentTools = true;
      await controller.select('group/g1', publish: false);
      await t.pumpWidget(_editorHost(controller, link.localAgent()));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('agent-tools-enabled')), findsNothing);

      controller.selected = 'remote/dev-peer/other';
      await t.pumpWidget(_editorHost(controller, link.localAgent()));
      await t.pumpAndSettle();
      expect(controller.isRemote, isTrue);
      expect(find.byKey(const ValueKey('agent-tools-enabled')), findsNothing);

      link.policies['agent/one'] = AgentToolPolicy(
        enabled: true,
        targetDeviceId: 'dev-offline',
      );
      await controller.select('agent/one', publish: false);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 430,
              child: AgentToolsCard(state: controller),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(
        t
            .widget<SwitchListTile>(
              find.byKey(const ValueKey('agent-tools-enabled')),
            )
            .value,
        isTrue,
      );
      expect(find.text('所选设备（离线或未列出）'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    },
  );

  test('saveDeviceToolPermission keeps current thread and messages', () async {
    final link = _ToolsLink();
    final session = LocalSession(link);
    addTearDown(session.dispose);
    session.online = true;
    session.view = link.snapshot();
    final controller = WorkspaceController(
      session,
      const GitHubAccount('owner', '测试用户', 'owner'),
    );
    await controller.select('group/g1', publish: false);
    expect(controller.selected, 'group/g1');
    expect(controller.book.messages.single.text, '保留的消息');

    final ok = await controller.saveDeviceToolPermission(
      allowRemote: true,
      allowShell: true,
      allowWrite: false,
      rootDir: '/srv/agent-root',
    );

    expect(ok, isTrue);
    expect(controller.error, isEmpty);
    expect(link.toolCommands, hasLength(1));
    final cmd = link.toolCommands.single;
    expect(cmd.action, ConversationAction.SET_DEVICE_TOOL_PERMISSION);
    expect(cmd.thread, isEmpty);
    expect(cmd.toolPermission.allowRemote, isTrue);
    expect(cmd.toolPermission.allowShell, isTrue);
    expect(cmd.toolPermission.allowWrite, isFalse);
    expect(cmd.toolPermission.rootDir, '/srv/agent-root');

    expect(controller.selected, 'group/g1');
    expect(controller.book.thread, 'group/g1');
    expect(controller.book.messages, hasLength(1));
    expect(controller.book.messages.single.text, '保留的消息');
    expect(controller.toolPermission?.allowRemote, isTrue);
    expect(controller.toolPermission?.allowShell, isTrue);
    expect(controller.toolPermission?.allowWrite, isFalse);
    expect(controller.toolPermission?.rootDir, '/srv/agent-root');
    expect(controller.book.hasToolPermission(), isTrue);
    expect(controller.book.toolPermission.rootDir, '/srv/agent-root');
    controller.dispose();
  });

  testWidgets(
    'settings permissions section renders and saves device tool permission',
    (t) async {
      t.view.physicalSize = const Size(1100, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final link = _ToolsLink()
        ..devicePermission = DeviceToolPermission(rootDir: '/initial');
      final controller = await _readyController(t, link);

      await t.pumpWidget(
        MaterialApp(
          home: SettingsPage(
            state: controller,
            initial: SettingsSection.permissions,
            onSignOut: () async {},
            devices: (_) {},
            manageAgent: (_) {},
            manageGroup: (_) {},
          ),
        ),
      );
      await t.pumpAndSettle();

      expect(find.text('本机基础工具权限（同账号调用）'), findsOneWidget);
      final remoteKey = const ValueKey('device-tool-allow-remote');
      final shellKey = const ValueKey('device-tool-allow-shell');
      final writeKey = const ValueKey('device-tool-allow-write');
      expect(t.widget<Switch>(find.byKey(remoteKey)).value, isFalse);
      expect(t.widget<Switch>(find.byKey(shellKey)).onChanged, isNull);
      expect(t.widget<Switch>(find.byKey(writeKey)).onChanged, isNull);
      expect(
        t
            .widget<TextField>(find.byKey(const ValueKey('device-tool-root')))
            .controller!
            .text,
        '/initial',
      );

      await _tapVisible(t, find.byKey(remoteKey));
      expect(t.widget<Switch>(find.byKey(remoteKey)).value, isTrue);
      expect(t.widget<Switch>(find.byKey(shellKey)).onChanged, isNotNull);
      await _tapVisible(t, find.byKey(shellKey));
      await _tapVisible(t, find.byKey(writeKey));
      expect(t.widget<Switch>(find.byKey(writeKey)).value, isTrue);

      await t.enterText(
        find.byKey(const ValueKey('device-tool-root')),
        '/srv/shared',
      );
      await t.pump();
      await _tapVisible(
        t,
        find.byKey(const ValueKey('save-device-tool-permission')),
      );

      expect(link.toolCommands, hasLength(1));
      final cmd = link.toolCommands.single;
      expect(cmd.action, ConversationAction.SET_DEVICE_TOOL_PERMISSION);
      expect(cmd.thread, isEmpty);
      expect(cmd.toolPermission.allowRemote, isTrue);
      expect(cmd.toolPermission.allowShell, isTrue);
      expect(cmd.toolPermission.allowWrite, isTrue);
      expect(cmd.toolPermission.rootDir, '/srv/shared');
      expect(controller.toolPermission?.rootDir, '/srv/shared');
      expect(controller.selected, 'agent/one');
      expect(controller.book.messages.single.text, '保留的消息');
      expect(find.text('已保存本机基础工具权限'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    },
  );
}
