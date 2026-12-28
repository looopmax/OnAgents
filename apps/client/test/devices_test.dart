import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/devices/device_art.dart';
import 'package:onagents/local/generated/local.pb.dart';
import 'package:onagents/local/transport.dart';

import 'local_test.dart' show MemoryLink, fixture, show, tap;

class _Link extends MemoryLink {
  _Link() : super(fixture(Stage.ACCEPTED, versions: 1)) {
    snapshot.device = DeviceProfile(
      id: 'private-profile',
      name: '书房工作站',
      platform: 'Linux',
      architecture: 'x86_64',
      revision: 3,
    );
    snapshot.selected.executionDevice = snapshot.device.deepCopy();
    snapshot.selected.sources.clear();
  }

  @override
  Future<Reply> request(Command c) async {
    if (c.operation == Operation.DISCOVER_DEVICES) {
      snapshot.discovery = DiscoveryView(
        activityId: c.commandId,
        secondsLeft: 120,
        nearby: [
          NearbyDevice(token: 'x', name: '随身手机', platform: 'Android'),
          NearbyDevice(
            token: 'y',
            name: '名称很长的另一台设备使用者也应当能看清这句话',
            platform: 'macOS',
          ),
        ],
      );
    } else if (c.operation == Operation.END_DISCOVERY) {
      snapshot.clearDiscovery();
    } else if (c.operation == Operation.RENAME_DEVICE) {
      snapshot.device.name = c.text;
      snapshot.device.revision++;
    }
    return super.request(c);
  }

  List<Command> get edits =>
      requests.where((r) => r.operation != Operation.SYNC).toList();
}

Future<void> _open(WidgetTester tester, _Link link, Size size) async {
  await show(tester, link, size: size);
  if (size.width < 790) {
    await tap(tester, find.byTooltip('我的设备'));
  } else {
    await tap(tester, find.byKey(const ValueKey('devices')));
  }
  await tester.pumpAndSettle();
  expect(find.text('书房工作站'), findsOneWidget);
  expect(link.edits, isEmpty);
}

void main() {
  for (final size in const [Size(1320, 860), Size(350, 640), Size(760, 360)]) {
    testWidgets(
      'device discovery is explicit, temporary and untrusted at $size',
      (t) async {
        final link = _Link();
        await _open(t, link, size);
        expect(find.text('private-profile'), findsNothing);
        await tap(t, find.text('开启 2 分钟发现'));
        final start = link.edits.single;
        expect(start.operation, Operation.DISCOVER_DEVICES);
        expect(start.deviceId, link.snapshot.device.id);
        expect(start.revision, 3);
        expect(start.paths, isEmpty);
        expect(start.hasUiEvent(), isFalse);
        expect(find.text('未配对'), findsNWidgets(2));
        expect(find.text('随身手机'), findsOneWidget);
        expect(find.byTooltip('修改设备名称'), findsNothing);
        await tap(t, find.text('关闭发现'));
        expect(link.edits.last.operation, Operation.END_DISCOVERY);
        expect(link.edits.last.expectedActivity, start.commandId);
        expect(find.text('未配对'), findsNothing);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'multi-device preview cannot change the real workspace at $size',
      (t) async {
        final link = _Link();
        await _open(t, link, size);
        await tap(t, find.text('查看多设备示例'));
        expect(find.text('模拟'), findsOneWidget);
        expect(find.byType(DeviceArt), findsAtLeastNWidgets(4));
        await tap(t, find.byKey(const ValueKey('device-example-2')));
        expect(find.textContaining('原件保留在这台电脑'), findsOneWidget);
        await tap(t, find.byKey(const ValueKey('device-example-1')));
        expect(find.textContaining('在路上查看'), findsOneWidget);
        expect(link.edits, isEmpty);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('rename is version-bound and preserves the execution label', (
    t,
  ) async {
    final link = _Link();
    await _open(t, link, const Size(1320, 860));
    await tap(t, find.byTooltip('修改设备名称'));
    await t.enterText(find.byType(TextField).last, '客厅电脑');
    await t.pump();
    await tap(t, find.text('保存名称'));
    final submitted = link.edits.single;
    expect(submitted.operation, Operation.RENAME_DEVICE);
    expect(submitted.deviceId, 'private-profile');
    expect(submitted.revision, 3);
    expect(submitted.version, protocolVersion);
    await tap(t, find.byTooltip('关闭'));
    expect(find.text('书房工作站 · Linux'), findsOneWidget);
    expect(find.text('现名 客厅电脑'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
}
