import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/settings/settings_page.dart';
import 'package:onagents/workspace/controller.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';

class _Link implements LocalTransport {
  final snapshot = Snapshot(
    capabilities: HostCapabilities(conversations: true, deviceNaming: true),
  );
  @override
  Future<void> start() async {}
  final edits = <Command>[];
  String latestName = '当前名称';
  int latestRevision = 7;
  bool timeout = false;
  final receipts = <DeviceNameState>[];
  @override
  Future<Reply> request(Command command) async {
    if (command.operation == Operation.SYNC) {
      return Reply(version: protocolVersion, snapshot: snapshot.deepCopy());
    }
    if (!command.hasDeviceName()) throw StateError('unexpected command');
    edits.add(command);
    final op = command.deviceName;
    if (timeout) {
      timeout = false;
      throw TimeoutException('lost receipt');
    }
    final state = receipts.removeAt(0);
    final write = edits
        .where((c) => c.commandId == op.requestId || c == command)
        .first
        .deviceName;
    final conflict = state == DeviceNameState.NAME_CONFLICT;
    final ready = state == DeviceNameState.NAME_READY;
    return Reply(
      version: protocolVersion,
      deviceName: DeviceNameResult(
        deviceId: op.deviceId,
        requestId: op.requestId.isEmpty ? command.commandId : op.requestId,
        state: state,
        name: conflict
            ? '新名称'
            : ready
            ? (write.name.isEmpty ? latestName : write.name)
            : '',
        revision: conflict
            ? 8
            : ready
            ? (write.name.isEmpty ? latestRevision : 9)
            : 0,
      ),
    );
  }
}

class _Workspace extends WorkspaceController {
  _Workspace(_Link link)
    : super(
        LocalSession(link),
        const GitHubAccount('fixture-owner', '测试', 'test'),
      ) {
    session.view = link.snapshot;
    session.online = true;
  }

  @override
  final accountDevices = [
    AccountDevice(id: 'peer', hostId: 'a' * 64, name: '目录缓存', online: true),
    AccountDevice(id: 'other', hostId: 'b' * 64, name: '目录缓存', online: false),
  ];
  @override
  bool get directoryReady => online;
  @override
  bool get hasDirectory => true;
  int refreshes = 0;
  @override
  Future<void> refreshDirectory() async {
    refreshes++;
    accountDevices.first.name = '编辑后';
    notifyListeners();
  }

  void replacePeer() {
    accountDevices.first.hostId = 'c' * 64;
    notifyListeners();
  }
}

Future<_Workspace> _open(WidgetTester t, _Link link) async {
  final state = _Workspace(link);
  t.view.physicalSize = const Size(1050, 940);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  addTearDown(() {
    state.session.dispose();
  });
  await t.pumpWidget(
    MaterialApp(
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
  return state;
}

void main() {
  final edit = find.byTooltip('修改设备名称');
  const ready = DeviceNameState.NAME_READY;
  testWidgets(
    'one reachable target, poll, deliberate conflict resolution and refresh',
    (t) async {
      final link = _Link()
        ..receipts.addAll([
          DeviceNameState.NAME_PENDING,
          ready,
          DeviceNameState.NAME_CONFLICT,
          DeviceNameState.NAME_PENDING,
          ready,
        ]);
      final state = await _open(t, link);
      expect(edit, findsOneWidget);
      await t.tap(edit);
      await t.pump();
      await t.pump(const Duration(milliseconds: 650));
      await t.pumpAndSettle();
      expect(link.edits[1].deviceName.requestId, link.edits.first.commandId);
      expect(find.text('当前名称'), findsOneWidget);
      expect(find.textContaining('fixture-owner'), findsNothing);
      expect(find.textContaining('a' * 64), findsNothing);
      await t.enterText(find.byType(TextField).last, '编辑后');
      await t.pump();
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      expect(link.edits.last.deviceName.revision, 7);
      expect(find.textContaining('新名称'), findsOneWidget);
      expect(find.text('编辑后'), findsOneWidget);
      expect(state.refreshes, 0);
      await t.tap(find.text('确认替换'));
      await t.pump();
      expect(link.edits.last.deviceName.revision, 8);
      expect(link.edits.last.deviceName.name, '编辑后');
      expect(state.refreshes, 0);
      await t.pump(const Duration(milliseconds: 650));
      await t.pumpAndSettle();
      expect(link.edits.last.deviceName.requestId, link.edits[3].commandId);
      expect(state.refreshes, 1);
      expect(find.text('编辑后'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('open device settings refreshes local name on the next sync', (
    t,
  ) async {
    final link = _Link()
      ..snapshot.device = DeviceProfile(
        id: 'mac-install',
        name: '当前名称',
        platform: 'macOS',
        revision: 7,
      );
    final state = await _open(t, link);
    await state.session.refresh();
    expect(find.text('当前名称'), findsOneWidget);

    link.snapshot.device
      ..name = '远端改名'
      ..revision = link.snapshot.device.revision + 1;
    await t.pump(const Duration(seconds: 4));
    await t.pump();

    expect(find.text('远端改名'), findsOneWidget);
    expect(state.session.view!.device.revision, 8);
    state.dispose();
    state.session.dispose();
    await t.pumpWidget(const SizedBox.shrink());
  });
  Future<void> saveDraft(WidgetTester t) async {
    await t.tap(edit);
    await t.pumpAndSettle();
    expect(find.text('当前名称'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, '编辑后');
    await t.pump();
    await t.tap(find.text('保存'));
    await t.pumpAndSettle();
    expect(find.text('编辑后'), findsOneWidget);
    expect(find.text('保存'), findsNothing);
  }

  for (final failure in [
    DeviceNameState.NAME_EXPIRED,
    DeviceNameState.NAME_UNAVAILABLE,
  ]) {
    testWidgets(
      'preserve draft after $failure and reread before resubmission',
      (t) async {
        final link = _Link()..receipts.addAll([ready, failure, ready, ready]);
        final state = await _open(t, link);
        await saveDraft(t);
        await t.tap(find.text('重新读取'));
        await t.pumpAndSettle();
        expect(find.text('编辑后'), findsOneWidget);
        expect(state.refreshes, 0);
        expect(link.edits, hasLength(3));
        await t.tap(find.text('保存'));
        await t.pumpAndSettle();
        expect(link.edits.last.deviceName.name, '编辑后');
        expect(link.edits.last.deviceName.revision, 7);
        expect(state.refreshes, 1);
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'a missing write receipt followed by matching name needs no second write',
    (t) async {
      final link = _Link()..receipts.addAll([ready, ready]);
      final state = await _open(t, link);
      await t.tap(edit);
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).last, '编辑后');
      await t.pump();
      link.timeout = true;
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      expect(find.textContaining('过期'), findsOneWidget);
      link.latestName = '编辑后';
      link.latestRevision = 8;
      await t.tap(find.text('重新读取'));
      await t.pumpAndSettle();
      expect(find.text('已确认设备名称为“编辑后”'), findsOneWidget);
      expect(state.refreshes, 1);
      expect(
        link.edits.where(
          (e) => e.deviceName.action == DeviceNameAction.SET_DEVICE_NAME,
        ),
        hasLength(1),
      );
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'reread after expiration exposes latest name and requires explicit replacement',
    (t) async {
      final link = _Link()
        ..receipts.addAll([ready, DeviceNameState.NAME_EXPIRED, ready, ready]);
      final state = await _open(t, link);
      await saveDraft(t);
      link.latestName = '另一人改名';
      link.latestRevision = 8;
      await t.tap(find.text('重新读取'));
      await t.pumpAndSettle();
      expect(find.textContaining('另一人改名'), findsOneWidget);
      expect(find.text('编辑后'), findsOneWidget);
      expect(find.text('保存'), findsNothing);
      expect(link.edits, hasLength(3));
      await t.tap(find.text('确认替换'));
      await t.pumpAndSettle();
      expect(link.edits.last.deviceName.revision, 8);
      expect(link.edits.last.deviceName.name, '编辑后');
      expect(state.refreshes, 1);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('old host cannot expose edit', (t) async {
    final link = _Link();
    link.snapshot.capabilities.deviceNaming = false;
    await _open(t, link);
    expect(edit, findsNothing);
    expect(link.edits, isEmpty);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'expiration requires reread and fingerprint replacement cancels edit',
    (t) async {
      final link = _Link()
        ..receipts.addAll([DeviceNameState.NAME_EXPIRED, ready]);
      final state = await _open(t, link);
      await t.tap(edit);
      await t.pumpAndSettle();
      expect(find.textContaining('过期'), findsOneWidget);
      await t.tap(find.text('重新读取'));
      await t.pumpAndSettle();
      state.replacePeer();
      await t.pumpAndSettle();
      expect(find.textContaining('关联已变更'), findsOneWidget);
      expect(find.text('保存'), findsNothing);
      expect(link.edits, hasLength(2));
      await t.pumpWidget(const SizedBox());
    },
  );
}
