import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';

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
    if (c.operation == Operation.RENAME_DEVICE) {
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
      'local device remains editable without discovery or examples at $size',
      (t) async {
        final link = _Link();
        await _open(t, link, size);
        expect(find.text('private-profile'), findsNothing);
        expect(find.byTooltip('修改设备名称'), findsOneWidget);
        expect(find.textContaining('附近'), findsNothing);
        expect(find.textContaining('开启 2 分钟发现'), findsNothing);
        expect(find.text('查看多设备示例'), findsNothing);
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
