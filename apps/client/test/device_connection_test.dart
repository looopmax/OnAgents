import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/devices/device_connection.dart';
import 'package:onagents/workspace/controller.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'local_test.dart' show MemoryLink, fixture;

class _Workspace extends WorkspaceController {
  _Workspace(super.session, super.account);
  final peer = AccountDevice(
    id: '4a80097b-8078-4fa6-9ed0-4287b2752526',
    hostId: 'a' * 64,
    name: '书房设备',
    platform: 'macOS',
    online: true,
  );
  @override
  List<AccountDevice> get accountDevices => [peer];
  @override
  String get localDeviceId => 'local-device';
  @override
  bool get directoryReady => session.online;
  void setOnline(bool value) {
    peer.online = value;
    notifyListeners();
  }
}

class _Probe extends DeviceReachabilityProbe {
  _Probe(super.transport, super.owner);
  final requests = <Completer<DeviceProbeResult>>[];
  @override
  Future<DeviceProbeResult> check(
    AccountDevice peer, {
    bool Function()? isCancelled,
  }) {
    final pending = Completer<DeviceProbeResult>();
    requests.add(pending);
    return pending.future;
  }

  void finish(DeviceProbeOutcome outcome, [int ms = 51]) {
    requests.last.complete(
      DeviceProbeResult(
        outcome: outcome,
        elapsed: Duration(milliseconds: ms),
      ),
    );
  }
}

void main() {
  const ipv6 = '2001:db8:1234:5678::abcd';
  late _Workspace state;
  late _Probe probe;
  late String route;
  late int reads;
  late int managed;
  Future<void> open(
    WidgetTester t, {
    Size size = const Size(950, 850),
    double scale = 1,
  }) async {
    final snapshot = fixture(null)..capabilities.deviceNaming = true;
    final session = LocalSession(MemoryLink(snapshot));
    state = _Workspace(
      session,
      const GitHubAccount(
        'owner',
        '用户',
        'user',
        verifiedEmail: 'user@example.com',
      ),
    );
    session
      ..online = true
      ..view = snapshot;
    probe = _Probe(session.transport, state.account.id);
    route = 'iroh';
    reads = managed = 0;
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(() {
      t.view.reset();
      state.dispose();
      session.dispose();
    });
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: SingleChildScrollView(
              child: DeviceConnection(
                state: state,
                peer: state.peer.deepCopy(),
                facts: (
                  system: 'macOS',
                  architecture: 'arm64',
                  user: 'owner',
                  hostname: 'desk.example.test',
                  addresses: ['192.0.2.4', ipv6],
                ),
                hasReport: false,
                onManage: () => managed++,
                probe: probe,
                readTransportStatus: () async {
                  reads++;
                  return {
                    'device_uuid': 'local-device',
                    'transport': 'iroh',
                    'confirmed_routes': {state.peer.id: route},
                  };
                },
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  final test = find.text('测试连接');
  Future<void> start(WidgetTester t) async {
    await t.ensureVisible(test);
    await t.tap(test);
    await t.pump();
    expect(find.text('连接中'), findsOneWidget);
  }

  testWidgets(
    'desktop: heartbeat, timeout, failure, fresh path on retry, expiry',
    (t) async {
      await open(t);
      expect(
        t.getTopLeft(find.text('待检测')).dx,
        lessThan(t.getTopLeft(find.text('书房设备')).dx),
      );
      expect(find.text('在线'), findsOneWidget);
      expect(find.text('已连接'), findsNothing);
      expect(find.text('可用'), findsNothing);
      expect(probe.requests, isEmpty);
      await start(t);
      probe.finish(DeviceProbeOutcome.timeout);
      await t.pumpAndSettle();
      expect(find.text('连接超时'), findsOneWidget);
      expect(find.textContaining('设备有在线心跳'), findsOneWidget);
      await start(t);
      probe.finish(DeviceProbeOutcome.failed);
      await t.pumpAndSettle();
      expect(find.text('连接失败'), findsOneWidget);
      expect(reads, 0);
      await start(t);
      probe.finish(DeviceProbeOutcome.reachable);
      await t.pumpAndSettle();
      expect(find.text('已连接'), findsOneWidget);
      expect(find.text('iroh 加密连接'), findsOneWidget);
      expect(find.text('约 51 ms'), findsOneWidget);
      await start(t);
      expect(find.text('iroh 加密连接'), findsNothing);
      expect(find.text('约 51 ms'), findsNothing);
      route = 'relay';
      probe.finish(DeviceProbeOutcome.reachable, 112);
      await t.pumpAndSettle();
      expect(find.text('iroh 加密连接'), findsNothing);
      expect(find.text('约 112 ms'), findsOneWidget);
      await t.pump(const Duration(seconds: 31));
      expect(find.text('待检测'), findsOneWidget);
      expect(find.text('iroh 加密连接'), findsNothing);
      expect(find.text('约 112 ms'), findsNothing);
    },
  );

  testWidgets('offline and certificate replacement invalidate running probes', (
    t,
  ) async {
    await open(t);
    await start(t);
    state.setOnline(false);
    await t.pump();
    expect(find.text('设备离线'), findsOneWidget);
    await t.tap(test);
    expect(probe.requests, hasLength(1));
    state.setOnline(true);
    await t.pump();
    probe.finish(DeviceProbeOutcome.reachable);
    await t.pumpAndSettle();
    expect(reads, 0);
    expect(find.text('待检测'), findsOneWidget);
    await start(t);
    probe.finish(DeviceProbeOutcome.reachable);
    await t.pumpAndSettle();
    expect(find.text('已连接'), findsOneWidget);
    state.peer.hostId = 'b' * 64;
    state.setOnline(true);
    await t.pumpAndSettle();
    expect(find.text('已连接'), findsNothing);
    expect(find.text('iroh 加密连接'), findsNothing);
    expect(find.text('暂不可检测'), findsOneWidget);
  });

  testWidgets(
    'mobile: management and complete addresses, IDs and copy at 2× scale',
    (t) async {
      await open(t, size: const Size(320, 640), scale: 2);
      expect(
        t.getTopLeft(test).dy,
        lessThan(t.getTopLeft(find.text('书房设备')).dy),
      );
      final manage = find.text('管理设备');
      await t.ensureVisible(manage);
      await t.tap(manage);
      await t.pumpAndSettle();
      expect(managed, 1);
      final copied = <String>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add(call.arguments['text'] as String);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      for (final (label, value) in [
        ('设备域名', 'desk.example.test'),
        ('IPv4', '192.0.2.4'),
        ('IPv6', ipv6),
        ('设备 ID', state.peer.id),
        ('证书指纹', state.peer.hostId),
      ]) {
        expect(find.text(value), findsOneWidget);
        final copy = find.byTooltip('复制$label');
        await t.ensureVisible(copy);
        await t.pumpAndSettle();
        await t.tap(copy);
        await t.pump();
        expect(copied.last, value);
      }
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
