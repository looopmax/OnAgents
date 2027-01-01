import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/devices/devices.dart';
import 'package:onagents/devices/topology.dart';
import 'package:onagents/devices/topology_model.dart';
import 'package:onagents/settings/settings_page.dart';
import 'package:onagents/workspace/controller.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

const _owner = 'test-user';
const _localAccountId = 'uuid-local';
final _fpA = 'a' * 64;
final _fpB = 'b' * 64;
final _fpC = 'c' * 64;

Future<void> _loadFontsIfPresent() async {
  Future<void> load(String family, String path) async {
    try {
      final file = File(path);
      if (!file.existsSync()) return;
      final bytes = await file.readAsBytes();
      await (FontLoader(
        family,
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    } catch (_) {}
  }

  await load(
    'PingFang SC',
    '/System/Library/AssetsV2/com_apple_MobileAsset_Font7/eb257c12d1a51c8c661b89f30eec56cacf9b8987.asset/AssetData/STHEITI.ttf',
  );
  await load('PingFang SC', '/System/Library/Fonts/Hiragino Sans GB.ttc');
  await load(
    'MaterialIcons',
    '/opt/homebrew/share/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  await load(
    'packages/lucide_icons_flutter/Lucide',
    Platform.environment['OA_TEST_LUCIDE'] ??
        '${Platform.environment['HOME']}/.pub-cache/hosted/pub.dev/lucide_icons_flutter-4.0.5/assets/lucide.ttf',
  );
}

class _TopoPort implements LocalTransport {
  final commands = <Command>[];
  final _requestIds = <String, String>{};
  final _checks = <String, int>{};

  bool Function(String deviceId)? neverReply;
  int checksBeforeReply = 1;
  bool unavailableProfile = false;
  Set<String> offlineIds = {};

  List<Command> get deviceCommands =>
      commands.where((c) => c.operation == Operation.DEVICE_NAME).toList();

  List<Command> get requests => deviceCommands
      .where((c) => c.deviceName.action == DeviceNameAction.REQUEST_DEVICE_NAME)
      .toList();

  @override
  Future<void> start() async {}

  @override
  Future<Reply> request(Command c) async {
    commands.add(c);
    if (c.operation != Operation.DEVICE_NAME) {
      return Reply(version: protocolVersion);
    }
    final op = c.deviceName;
    final id = op.deviceId;
    if (op.action == DeviceNameAction.REQUEST_DEVICE_NAME) {
      if (offlineIds.contains(id)) {
        return Reply(version: protocolVersion, error: '请等待两台设备恢复连接后再试。');
      }
      _requestIds[id] = c.commandId;
      _checks[id] = 0;
      return Reply(
        version: protocolVersion,
        deviceName: DeviceNameResult(
          deviceId: id,
          requestId: c.commandId,
          state: DeviceNameState.NAME_PENDING,
        ),
      );
    }
    if (op.action == DeviceNameAction.CHECK_DEVICE_NAME) {
      final count = (_checks[id] ?? 0) + 1;
      _checks[id] = count;
      final never = neverReply?.call(id) == true;
      final ready = !never && count > checksBeforeReply;
      final unavailable = unavailableProfile;
      return Reply(
        version: protocolVersion,
        deviceName: DeviceNameResult(
          deviceId: id,
          requestId: op.requestId,
          state: ready
              ? (unavailable
                    ? DeviceNameState.NAME_UNAVAILABLE
                    : DeviceNameState.NAME_READY)
              : DeviceNameState.NAME_PENDING,
          name: ready && !unavailable ? '设备' : '',
          revision: ready && !unavailable ? 2 : 0,
        ),
      );
    }
    throw StateError('Unexpected device name action ${op.action}');
  }
}

class _TopoState extends WorkspaceController {
  _TopoState(
    super.session,
    super.account, {
    required this.directoryList,
    required this.dirReady,
  });

  final List<AccountDevice> directoryList;
  bool dirReady;

  @override
  List<AccountDevice> get accountDevices => directoryList;

  @override
  String get localDeviceId => _localAccountId;

  @override
  bool get directoryReady => dirReady && session.online;

  @override
  bool get directoryPaused => session.online && !dirReady;

  @override
  bool get hasDirectory => true;
}

Future<CoordinatorContext> _unusedContext() async =>
    throw StateError('loadContext should not be called in fake probe');

class _FakeCoordinatorProbe extends CoordinatorProbe {
  _FakeCoordinatorProbe(this.handler) : super(loadContext: _unusedContext);

  final FutureOr<CoordinatorProbeResult?> Function(
    int call,
    bool Function()? isCancelled,
  )
  handler;
  int calls = 0;

  @override
  Future<CoordinatorProbeResult?> check({bool Function()? isCancelled}) async {
    final index = calls++;
    return handler(index, isCancelled);
  }
}

class _Fixture {
  _Fixture({bool includeOffline = true, int? now}) {
    final time = now ?? topologyNow();
    port = _TopoPort()..offlineIds = {if (includeOffline) 'uuid-c'};
    snapshot = Snapshot(
      device: DeviceProfile(
        id: 'local-profile',
        name: '随身工作站',
        platform: 'Linux',
        architecture: 'x86_64',
        revision: 2,
      ),
      capabilities: HostCapabilities(
        conversations: true,
        deviceOnly: true,
        deviceNaming: true,
        hostInspection: true,
      ),
    );
    session = LocalSession(port);
    state =
        _TopoState(
            session,
            const GitHubAccount(_owner, '测试用户', 'tester'),
            directoryList: [
              AccountDevice(
                id: 'uuid-a',
                hostId: _fpA,
                name: 'MacBook Pro',
                platform: 'macOS',
                online: true,
                lastSeenAt: time,
              ),
              AccountDevice(
                id: 'uuid-b',
                hostId: _fpB,
                name: 'Windows Studio',
                platform: 'Windows',
                online: true,
                lastSeenAt: time,
              ),
              if (includeOffline)
                AccountDevice(
                  id: 'uuid-c',
                  hostId: _fpC,
                  name: '离线旧本',
                  platform: 'Linux',
                  online: false,
                  lastSeenAt: time - 240,
                ),
            ],
            dirReady: true,
          )
          ..book.groups.add(
            ChatGroup(
              id: 'g-review',
              name: '周报复盘',
              homeDeviceId: 'uuid-a',
              revision: 1,
            ),
          );
    session.online = true;
    session.view = snapshot;
  }

  final clock = _FakeClock();
  late final Snapshot snapshot;
  late final _TopoPort port;
  late final LocalSession session;
  late final _TopoState state;

  void dispose() {
    state.dispose();
    session.dispose();
  }
}

Widget _app(Widget home, {bool dark = false, double textScale = 1}) =>
    MaterialApp(
      theme: buildTheme(dark: dark),
      darkTheme: buildTheme(dark: true),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) {
        setDesignDarkMode(Theme.of(context).brightness == Brightness.dark);
        return MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        );
      },
      home: home,
    );

Future<void> _pumpWidget(
  WidgetTester t,
  Widget home, {
  Size size = const Size(1280, 860),
  bool dark = false,
  double textScale = 1,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  addTearDown(() => setDesignDarkMode(false));
  await t.pumpWidget(_app(home, dark: dark, textScale: textScale));
  await t.pump();
  await t.pump(const Duration(milliseconds: 50));
}

Future<void> _tap(WidgetTester t, Finder finder) async {
  await t.ensureVisible(finder.first);
  await t.pump();
  await t.tap(finder.first);
  await t.pump();
}

class _FakeClock {
  Duration value = Duration.zero;
}

Future<void> _pumpFake(
  WidgetTester t,
  _Fixture fx,
  Duration total, {
  Duration step = const Duration(milliseconds: 50),
}) async {
  var elapsed = Duration.zero;
  while (elapsed < total) {
    fx.clock.value += step;
    await t.pump(step);
    elapsed += step;
  }
  await t.pump();
}

DeviceReachabilityProbe _fastProbe(_Fixture fx, {int timeoutMs = 3000}) =>
    DeviceReachabilityProbe(
      fx.port,
      _owner,
      localDeviceId: _localAccountId,
      timeout: Duration(milliseconds: timeoutMs),
      pollInterval: const Duration(milliseconds: 20),
      readElapsed: () => fx.clock.value,
    );

void main() {
  setUpAll(_loadFontsIfPresent);

  test('only a linked manager or a managed peer is a direct route', () {
    final hosts = HostDirectory(
      hostId: 'local',
      role: HostRole.PARTICIPANT,
      managerId: _fpA,
      peers: [LinkedHost(hostId: _fpB, online: true)],
    );
    expect(directLinkState(hosts, _fpB), DirectLinkState.unrelated);
    hosts.role = HostRole.MANAGER;
    expect(directLinkState(hosts, _fpB), DirectLinkState.online);
    hosts.peers.single.online = false;
    expect(directLinkState(hosts, _fpB), DirectLinkState.linked);
    hosts.paused = true;
    expect(directLinkState(hosts, _fpB), DirectLinkState.paused);
    expect(directLinkState(null, _fpB), DirectLinkState.unknown);
  });

  test(
    'a ready endpoint is not a peer receipt and stale accounts are ignored',
    () {
      final data = <String, dynamic>{
        'live_connected': true,
        'transport': 'iroh',
        'device_uuid': _localAccountId,
        'confirmed_routes': {'a': 'iroh', 'b': 'relay', 'c': 'unknown'},
        'iroh_ready_devices': ['a'],
      };
      final status = TopologyTransportStatus.parse(data, _localAccountId);
      expect(status.routes, {'a': 'iroh'});
      expect(status.irohReady, {'a'});
      expect(
        TopologyTransportStatus.parse(data, 'different').connected,
        isNull,
      );
      expect(
        TopologyTransportStatus.parse({
          'live_connected': true,
        }, _localAccountId).routes,
        isEmpty,
      );
    },
  );

  testWidgets(
    'independent iroh receipt is visible without a management relationship',
    (t) async {
      final fx = _Fixture();
      addTearDown(fx.dispose);
      fx.snapshot.hosts = HostDirectory(
        hostId: 'local',
        role: HostRole.MANAGER,
      );
      fx.state.directoryList[0].online = false;
      await _pumpWidget(
        t,
        DeviceTopologyPage(
          state: fx.state,
          readTransportStatus: () async => {
            'transport': 'iroh',
            'device_uuid': _localAccountId,
            'live_connected': false,
            'iroh_ready_devices': ['uuid-b'],
            'confirmed_routes': {'uuid-b': 'iroh'},
          },
        ),
      );
      await t.pump();
      expect(find.text('消息通道就绪'), findsOneWidget);
      expect(find.text('iroh 加密连接'), findsOneWidget);
      expect(find.text('未建立直连关系'), findsNothing);
      expect(fx.port.requests, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'an online heartbeat and unavailable iroh are displayed separately',
    (t) async {
      final fx = _Fixture();
      addTearDown(fx.dispose);
      fx.snapshot.hosts = HostDirectory(
        hostId: 'local',
        role: HostRole.MANAGER,
      );
      fx.state.directoryList[0].online = false;
      await _pumpWidget(
        t,
        DeviceTopologyPage(
          state: fx.state,
          readTransportStatus: () async => {
            'transport': 'iroh',
            'device_uuid': _localAccountId,
            'live_connected': false,
            'live_state': 'retrying',
            'live_error': '密钥登记失败',
          },
        ),
      );
      await t.pump();
      expect(find.text('正在重连'), findsOneWidget);
      expect(find.text('密钥登记失败'), findsOneWidget);
      expect(find.text('未上报'), findsWidgets);
      expect(find.text('未确认路径'), findsOneWidget);
      expect(fx.port.requests, isEmpty);
      await _tap(t, find.byKey(const ValueKey('topology-run-check')));
      expect(fx.port.requests.single.deviceName.deviceId, 'uuid-b');
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 1));
    },
  );

  group('TopologyData and edge semantics', () {
    test('matches group home by account device ID and keeps stable order', () {
      final fx = _Fixture();
      addTearDown(fx.dispose);
      final data = TopologyData.fromState(fx.state);
      expect(data.local.name, '随身工作站');
      expect(data.peers, hasLength(3));
      final a = data.peers.firstWhere((p) => p.account?.id == 'uuid-a');
      expect(a.groupCoordinatorCount, 1);
      expect(a.roleLabels, equals(['群调度']));
      expect(data.local.groupCoordinatorCount, 0);
      final orderBefore = data.peers.map((p) => p.id).toList();

      fx.state.directoryList[0].online = false;
      fx.state.directoryList[0].lastSeenAt = topologyNow() - 120;
      final offlineData = TopologyData.fromState(fx.state);
      final offlineA = offlineData.peers.firstWhere(
        (p) => p.account?.id == 'uuid-a',
      );
      expect(offlineA.accountOnline, isFalse);
      expect(offlineData.peers.map((p) => p.id).toList(), orderBefore);

      final live = liveEdgeView(a, sessionOnline: true, directoryReady: true);
      expect(live.tone, TopologyEdgeTone.heartbeatOk);
      expect(live.lineStyle, TopologyLineStyle.dashed);
      expect(live.shortLabel, '心跳在线');

      final active = liveEdgeView(
        a,
        sessionOnline: true,
        directoryReady: true,
        result: const DeviceProbeResult(
          outcome: DeviceProbeOutcome.reachable,
          elapsed: Duration(milliseconds: 180),
          requestId: 'r1',
        ),
      );
      expect(active.tone, TopologyEdgeTone.probeOk);
      expect(active.lineStyle, TopologyLineStyle.solid);
      expect(active.shortLabel, '可达');
    });

    test(
      'deviceProbeBlocker enforces heartbeat freshness, directory and capability',
      () {
        final fx = _Fixture();
        addTearDown(fx.dispose);
        final a = fx.state.devices.firstWhere((d) => d.account.id == 'uuid-a');
        final c = fx.state.devices.firstWhere((d) => d.account.id == 'uuid-c');
        expect(deviceProbeBlocker(fx.state, a), isNull);
        expect(deviceProbeBlocker(fx.state, c), contains('心跳已过期'));

        fx.state.directoryList[0].lastSeenAt = topologyNow() - 70;
        fx.state.directoryList[0].online = true;
        expect(deviceProbeBlocker(fx.state, a), contains('心跳已过期'));

        fx.state.directoryList[0].lastSeenAt = topologyNow();
        fx.state.dirReady = false;
        expect(deviceProbeBlocker(fx.state, a), contains('重连'));
        fx.state.dirReady = true;

        fx.snapshot.capabilities.deviceNaming = false;
        expect(deviceProbeBlocker(fx.state, a), contains('不支持'));
      },
    );

    test(
      'Coordinator edge reflects HTTP reachability while auth stays separate',
      () {
        final result = CoordinatorProbeResult(
          checkedAt: DateTime(2026, 12, 31, 10, 0, 0),
          health: CoordinatorHealthStatus.reachable,
          healthHttpStatus: 200,
          healthRttMs: 38,
          auth: CoordinatorAuthStatus.unauthorized,
          authCode: 'INVALID_TOKEN',
        );
        final view = coordinatorEdgeView(
          targetNodeId: topologyCoordinatorId,
          result: result,
        );
        expect(view.tone, TopologyEdgeTone.probeOk);
        expect(view.shortLabel, '可达');
      },
    );
  });

  group('Collision-free fan layout', () {
    test(
      'keeps nodes disjoint, inside canvas and spokes clear at all sizes',
      () {
        for (final width in [320.0, 390.0, 1280.0]) {
          for (final count in [0, 1, 2, 3, 5, 8, 14]) {
            for (final scale in [1.0, 2.0]) {
              final layout = computeTopologyLayout(
                viewportWidth: width,
                peerCount: count,
                textScale: scale,
              );
              expect(layout.size.width, greaterThanOrEqualTo(width));
              expect(
                layout.coordinatorCenter.dy,
                lessThan(layout.localCenter.dy),
              );
              final rects = <Rect>[
                Rect.fromCenter(
                  center: layout.localCenter,
                  width: layout.nodeWidth,
                  height: layout.nodeHeight,
                ),
                Rect.fromCenter(
                  center: layout.coordinatorCenter,
                  width: layout.nodeWidth,
                  height: layout.nodeHeight,
                ),
              ];
              for (var i = 0; i < layout.peerCenters.length; i++) {
                final center = layout.peerCenters[i];
                expect(
                  (center - layout.localCenter).distance,
                  greaterThan(layout.nodeWidth * 0.5),
                );
                rects.add(
                  Rect.fromCenter(
                    center: center,
                    width: layout.nodeWidth,
                    height: layout.nodeHeight,
                  ),
                );
              }
              expect(
                topologyLayoutSpokesClear(layout),
                isTrue,
                reason:
                    'spoke crossing at width=$width count=$count scale=$scale',
              );
              if (count == 1) {
                expect(
                  layout.peerCenters.first.dx,
                  greaterThan(layout.localCenter.dx),
                );
              }
              for (final r in rects) {
                expect(r.left, greaterThanOrEqualTo(0));
                expect(r.top, greaterThanOrEqualTo(0));
                expect(r.right, lessThanOrEqualTo(layout.size.width + 0.01));
                expect(r.bottom, lessThanOrEqualTo(layout.size.height + 0.01));
              }
              for (var i = 0; i < rects.length; i++) {
                for (var j = i + 1; j < rects.length; j++) {
                  expect(
                    rects[i].overlaps(rects[j]),
                    isFalse,
                    reason: 'overlap at width=$width count=$count scale=$scale',
                  );
                }
              }
            }
          }
        }

        const from = Offset(0, 0), to = Offset(200, 0);
        expect(topologyCurvePoint(from, to, -28, 0), from);
        expect(topologyCurvePoint(from, to, -28, 1), to);
        final a = topologyCurvePoint(from, to, -28, 0.5);
        final b = topologyCurvePoint(from, to, 28, 0.5);
        expect((a - b).distance, closeTo(28, 0.01));
      },
    );
  });

  group('Topology page interactions', () {
    testWidgets('嵌入式拓扑展示本机可用资源，筛选和全屏不会发起检测', (t) async {
      final fx = _Fixture();
      addTearDown(fx.dispose);
      fx.snapshot.localModel = Model(memoryMib: 2048, diskMib: 512);
      fx.snapshot.hosts = HostDirectory(
        hostId: 'local',
        role: HostRole.PARTICIPANT,
        managerId: _fpA,
        peers: [
          LinkedHost(hostId: _fpA, online: true),
          LinkedHost(hostId: _fpB, online: true),
        ],
      );
      await _pumpWidget(
        t,
        DeviceTopologyPage(
          state: fx.state,
          embedded: true,
          readTransportStatus: () async => {
            'transport': 'iroh',
            'device_uuid': _localAccountId,
            'iroh_ready_devices': ['uuid-a'],
          },
        ),
      );
      await t.pump();
      expect(find.byType(AppBar), findsNothing);
      expect(find.text('全网连接概览'), findsOneWidget);
      expect(find.text('1 / 3'), findsOneWidget);
      expect(find.text('2.0 GiB'), findsOneWidget);
      expect(find.text('512 MiB'), findsOneWidget);
      await _tap(t, find.byKey(const ValueKey('topology-resources')));
      expect(find.text('2.0 GiB'), findsNothing);
      await _tap(t, find.byTooltip('全屏'));
      expect(find.byKey(const ValueKey('topology-inspector')), findsNothing);
      await _tap(t, find.byTooltip('退出全屏'));
      await _tap(t, find.text('指标'));
      await t.enterText(find.byKey(const ValueKey('topology-search')), 'macOS');
      await t.pumpAndSettle();
      expect(find.text('2.0 GiB'), findsOneWidget);
      expect(
        find.byKey(
          ValueKey('topology-list-node-${topologyDeviceNodeId(_fpA)}'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(
          ValueKey('topology-list-node-${topologyDeviceNodeId(_fpB)}'),
        ),
        findsNothing,
      );
      expect(fx.port.deviceCommands, isEmpty);
      expect(t.takeException(), isNull);
    });

    testWidgets('Settings entry and topology search open the graph page', (
      t,
    ) async {
      final fx = _Fixture();
      addTearDown(fx.dispose);
      final coord = _FakeCoordinatorProbe((_, _) => null);
      addTearDown(coord.close);
      await _pumpWidget(
        t,
        SettingsPage(
          state: fx.state,
          initial: SettingsSection.devices,
          onSignOut: () async {},
          devices: (_) {},
          manageAgent: (_) {},
          manageGroup: (_) {},
        ),
      );
      expect(
        find.byKey(const ValueKey('settings-topology-entry')),
        findsOneWidget,
      );
      expect(coord.calls, 0);
      await _tap(t, find.byKey(const ValueKey('settings-topology-entry')));
      await t.pumpAndSettle();
      expect(find.byType(DeviceTopologyPage), findsOneWidget);
      expect(
        find.byKey(ValueKey('topology-node-${topologyDeviceNodeId(_fpA)}')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('topology-node-coordinator')),
        findsOneWidget,
      );
      expect(find.text('调度'), findsWidgets);
      expect(t.takeException(), isNull);
    });

    testWidgets('Settings search finds 设备与 Harness by 拓扑 keyword', (t) async {
      final fx = _Fixture();
      addTearDown(fx.dispose);
      await _pumpWidget(
        t,
        SettingsPage(
          state: fx.state,
          onSignOut: () async {},
          devices: (_) {},
          manageAgent: (_) {},
          manageGroup: (_) {},
        ),
      );
      final searchField = find.byType(TextField).first;
      await t.enterText(searchField, '拓扑');
      await t.pumpAndSettle();
      expect(find.text('设备与 Harness'), findsWidgets);
      expect(t.takeException(), isNull);
    });

    testWidgets(
      '我的设备 modal exposes topology entry when workspace is provided',
      (t) async {
        final fx = _Fixture();
        addTearDown(fx.dispose);
        await _pumpWidget(
          t,
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () =>
                      showDevices(context, fx.session, workspace: fx.state),
                  child: const Text('打开我的设备'),
                ),
              ),
            ),
          ),
        );
        await _tap(t, find.text('打开我的设备'));
        await t.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('devices-open-topology')),
          findsOneWidget,
        );
        await _tap(t, find.byKey(const ValueKey('devices-open-topology')));
        await t.pumpAndSettle();
        expect(find.byType(DeviceTopologyPage), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'Device→Device probe is active, passive before tap, and expires in 30s',
      (t) async {
        final fx = _Fixture();
        addTearDown(fx.dispose);
        final coord = _FakeCoordinatorProbe((_, _) async => null);
        addTearDown(coord.close);
        final targetNodeId = topologyDeviceNodeId(_fpA);
        await _pumpWidget(
          t,
          DeviceTopologyPage(
            state: fx.state,
            coordinatorProbe: coord,
            deviceProbe: _fastProbe(fx),
          ),
        );
        await t.pump();
        await t.pump(const Duration(milliseconds: 20));

        expect(
          find.descendant(
            of: find.byKey(const ValueKey('topology-live-result')),
            matching: find.text('心跳在线'),
          ),
          findsOneWidget,
        );
        expect(find.text('可达'), findsNothing);
        expect(fx.port.deviceCommands, isEmpty);

        await _tap(t, find.byKey(const ValueKey('topology-run-check')));
        expect(find.text('正在检测…'), findsOneWidget);
        await _pumpFake(t, fx, const Duration(milliseconds: 200));

        expect(
          find.descendant(
            of: find.byKey(const ValueKey('topology-live-result')),
            matching: find.textContaining('双向可达'),
          ),
          findsOneWidget,
        );
        final pill = find.byKey(
          ValueKey('topology-edge-pill-live:$targetNodeId'),
        );
        expect(pill, findsOneWidget);
        expect(
          find.descendant(of: pill, matching: find.text('可达')),
          findsOneWidget,
        );
        expect(fx.port.requests, hasLength(1));
        expect(
          fx.port.deviceCommands.every(
            (c) => c.operation == Operation.DEVICE_NAME,
          ),
          isTrue,
        );
        expect(
          fx.port.deviceCommands.any(
            (c) => c.deviceName.action == DeviceNameAction.SET_DEVICE_NAME,
          ),
          isFalse,
        );
        expect(
          fx.port.commands.any((c) => c.operation == Operation.INSPECT_HOST),
          isFalse,
        );

        await _pumpFake(
          t,
          fx,
          const Duration(seconds: 31),
          step: const Duration(seconds: 1),
        );
        expect(
          find.descendant(of: pill, matching: find.text('可达')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('topology-live-result')),
            matching: find.text('心跳在线'),
          ),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'offline peer cannot be actively probed and timeout is honest',
      (t) async {
        final fx = _Fixture();
        addTearDown(fx.dispose);
        final coord = _FakeCoordinatorProbe((_, _) async => null);
        addTearDown(coord.close);
        await _pumpWidget(
          t,
          DeviceTopologyPage(
            state: fx.state,
            coordinatorProbe: coord,
            deviceProbe: _fastProbe(fx, timeoutMs: 200),
          ),
        );

        await _tap(
          t,
          find.byKey(ValueKey('topology-node-${topologyDeviceNodeId(_fpC)}')),
        );
        expect(find.textContaining('心跳已过期'), findsWidgets);
        final disabled = t.widget<FilledButton>(
          find.byKey(const ValueKey('topology-run-check')),
        );
        expect(disabled.onPressed, isNull);
        expect(fx.port.deviceCommands, isEmpty);

        await _tap(
          t,
          find.byKey(ValueKey('topology-node-${topologyDeviceNodeId(_fpB)}')),
        );
        fx.port.neverReply = (id) => id == 'uuid-b';
        await _tap(t, find.byKey(const ValueKey('topology-run-check')));
        await _pumpFake(t, fx, const Duration(milliseconds: 400));
        expect(find.textContaining('超时未确认'), findsOneWidget);
        expect(find.textContaining('超时不代表对方关机或防火墙拦截'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('topology-live-result')),
            matching: find.textContaining('超时未确认'),
          ),
          findsOneWidget,
        );
        final timeoutPill = find.byKey(
          ValueKey('topology-edge-pill-live:${topologyDeviceNodeId(_fpB)}'),
        );
        expect(
          find.descendant(of: timeoutPill, matching: find.text('超时')),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'Coordinator check separates HTTP reachability from auth failures and 503',
      (t) async {
        final fx = _Fixture();
        addTearDown(fx.dispose);
        var mode = 0;
        final coord = _FakeCoordinatorProbe((_, _) async {
          if (mode == 0) {
            return CoordinatorProbeResult(
              checkedAt: DateTime.now(),
              health: CoordinatorHealthStatus.reachable,
              healthHttpStatus: 200,
              healthRttMs: 42,
              auth: CoordinatorAuthStatus.unauthorized,
              authHttpStatus: 401,
              authCode: 'INVALID_TOKEN',
            );
          }
          if (mode == 1) {
            return CoordinatorProbeResult(
              checkedAt: DateTime.now(),
              health: CoordinatorHealthStatus.reachable,
              healthHttpStatus: 200,
              healthRttMs: 31,
              auth: CoordinatorAuthStatus.dependencyUnavailable,
              authHttpStatus: 503,
              authCode: 'AUTH_UNAVAILABLE',
            );
          }
          return CoordinatorProbeResult(
            checkedAt: DateTime.now(),
            health: CoordinatorHealthStatus.timeout,
          );
        });
        addTearDown(coord.close);
        await _pumpWidget(
          t,
          DeviceTopologyPage(state: fx.state, coordinatorProbe: coord),
          size: const Size(1280, 860),
        );

        await _tap(
          t,
          find.byKey(const ValueKey('topology-summary-coordinator')),
        );
        await _tap(t, find.byKey(const ValueKey('topology-run-check')));
        await _pumpFake(t, fx, const Duration(milliseconds: 200));
        expect(coord.calls, 1);
        expect(find.textContaining('服务可达'), findsWidgets);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('topology-coordinator-health')),
            matching: find.textContaining('42 ms'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('topology-coordinator-auth')),
            matching: find.textContaining('登录令牌未通过验证'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('topology-edge-pill-coordinator')),
            matching: find.text('可达'),
          ),
          findsOneWidget,
        );

        mode = 1;
        await _tap(t, find.byKey(const ValueKey('topology-run-check')));
        await _pumpFake(t, fx, const Duration(milliseconds: 200));
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('topology-coordinator-auth')),
            matching: find.textContaining('上游 Auth 校验暂不可用'),
          ),
          findsOneWidget,
        );

        mode = 2;
        await _tap(t, find.byKey(const ValueKey('topology-run-check')));
        await _pumpFake(t, fx, const Duration(milliseconds: 200));
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('topology-edge-pill-coordinator')),
            matching: find.text('超时'),
          ),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      '全部检查 skips offline peers without sending probes and 停止 cancels work',
      (t) async {
        final fx = _Fixture(includeOffline: true);
        addTearDown(fx.dispose);
        final coord = _FakeCoordinatorProbe((_, _) async {
          return CoordinatorProbeResult(
            checkedAt: DateTime.now(),
            health: CoordinatorHealthStatus.reachable,
            healthHttpStatus: 200,
            healthRttMs: 25,
            auth: CoordinatorAuthStatus.verified,
            authRttMs: 60,
          );
        });
        addTearDown(coord.close);
        fx.port.neverReply = (id) => id == 'uuid-b';
        await _pumpWidget(
          t,
          DeviceTopologyPage(
            state: fx.state,
            coordinatorProbe: coord,
            deviceProbe: _fastProbe(fx, timeoutMs: 250),
          ),
        );

        await _tap(t, find.byKey(const ValueKey('topology-check-all')));
        await _pumpFake(t, fx, const Duration(milliseconds: 800));
        expect(coord.calls, 1);
        final requestedIds = fx.port.requests.map((c) => c.deviceName.deviceId);
        expect(requestedIds, containsAll(['uuid-a', 'uuid-b']));
        expect(requestedIds, isNot(contains('uuid-c')));
        expect(fx.port.deviceCommands.isNotEmpty, isTrue);

        fx.port.neverReply = (_) => true;
        await _tap(t, find.byKey(const ValueKey('topology-check-all')));
        await t.pump();
        expect(
          find.byKey(const ValueKey('topology-stop-check')),
          findsOneWidget,
        );
        await _tap(t, find.byKey(const ValueKey('topology-stop-check')));
        await t.pump();
        expect(find.text('正在检测…'), findsNothing);
        await _pumpFake(t, fx, const Duration(milliseconds: 500));
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'local node detail shortcut probes Coordinator and zoom/list controls work',
      (t) async {
        final fx = _Fixture();
        addTearDown(fx.dispose);
        final coord = _FakeCoordinatorProbe((_, _) async {
          return CoordinatorProbeResult(
            checkedAt: DateTime.now(),
            health: CoordinatorHealthStatus.reachable,
            healthHttpStatus: 200,
            healthRttMs: 19,
            auth: CoordinatorAuthStatus.verified,
          );
        });
        addTearDown(coord.close);
        await _pumpWidget(
          t,
          DeviceTopologyPage(
            state: fx.state,
            coordinatorProbe: coord,
            deviceProbe: _fastProbe(fx),
          ),
        );

        await _tap(t, find.byKey(const ValueKey('topology-node-local')));
        expect(
          find.byKey(const ValueKey('topology-local-check-coordinator')),
          findsOneWidget,
        );
        await _tap(
          t,
          find.byKey(const ValueKey('topology-local-check-coordinator')),
        );
        await _pumpFake(t, fx, const Duration(milliseconds: 150));
        expect(coord.calls, 1);

        final viewer = find.byKey(
          const ValueKey('topology-interactive-viewer'),
        );
        final before = t
            .widget<InteractiveViewer>(viewer)
            .transformationController!
            .value;
        await _tap(t, find.byKey(const ValueKey('topology-zoom-in')));
        final after = t
            .widget<InteractiveViewer>(viewer)
            .transformationController!
            .value;
        expect(
          after.getMaxScaleOnAxis(),
          greaterThan(before.getMaxScaleOnAxis()),
        );

        await _tap(t, find.text('列表'));
        expect(
          find.byKey(const ValueKey('topology-node-list')),
          findsOneWidget,
        );
        final bNodeId = topologyDeviceNodeId(_fpB);
        await _tap(t, find.byKey(ValueKey('topology-list-probe-$bNodeId')));
        await _pumpFake(t, fx, const Duration(milliseconds: 200));
        expect(
          fx.port.requests.any((c) => c.deviceName.deviceId == 'uuid-b'),
          isTrue,
        );
        expect(t.takeException(), isNull);
      },
    );

    for (final spec in [
      (size: const Size(390, 844), scale: 1.0, dark: false),
      (size: const Size(350, 640), scale: 1.0, dark: true),
      (size: const Size(320, 568), scale: 2.0, dark: false),
      (size: const Size(844, 390), scale: 1.0, dark: false),
    ]) {
      testWidgets(
        'responsive graph & list fit at ${spec.size} scale ${spec.scale}',
        (t) async {
          final fx = _Fixture();
          addTearDown(fx.dispose);
          final coord = _FakeCoordinatorProbe((_, _) async {
            return CoordinatorProbeResult(
              checkedAt: DateTime.now(),
              health: CoordinatorHealthStatus.reachable,
              healthHttpStatus: 200,
              healthRttMs: 40,
              auth: CoordinatorAuthStatus.verified,
            );
          });
          addTearDown(coord.close);
          await _pumpWidget(
            t,
            DeviceTopologyPage(state: fx.state, coordinatorProbe: coord),
            size: spec.size,
            dark: spec.dark,
            textScale: spec.scale,
          );
          expect(t.takeException(), isNull);
          expect(
            find.byKey(ValueKey('topology-node-coordinator')).hitTestable(),
            findsOneWidget,
          );
          await _tap(t, find.byKey(ValueKey('topology-node-coordinator')));
          expect(
            t
                .widget<FilledButton>(
                  find.byKey(const ValueKey('topology-run-check')),
                )
                .onPressed,
            isNotNull,
          );
          await _tap(t, find.byKey(const ValueKey('topology-run-check')));
          await _pumpFake(t, fx, const Duration(milliseconds: 200));
          expect(t.takeException(), isNull);

          await _tap(t, find.text('列表'));
          expect(
            find.byKey(const ValueKey('topology-node-list')),
            findsOneWidget,
          );
          expect(t.takeException(), isNull);

          await _tap(t, find.text('拓扑图'));
          expect(t.takeException(), isNull);
        },
      );
    }
  });
}
