import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_ui/onagents_ui.dart';

void main() {
  testWidgets('shared portraits use plain style indices and limit the stack', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: const Scaffold(body: AvatarStack([4, 2, 0, 3], size: 28)),
      ),
    );
    expect(t.widgetList<Avatar>(find.byType(Avatar)).map((a) => a.style), [
      4,
      2,
      0,
    ]);
  });

  testWidgets('a shared panel returns its choice on a small screen', (t) async {
    t.view.physicalSize = const Size(340, 360);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: const Scaffold(body: SizedBox()),
      ),
    );
    final value = panel<int>(
      t.element(find.byType(Scaffold)),
      '选择',
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.pop(context, 17),
          child: const Text('完成'),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('完成'));
    await t.pumpAndSettle();
    expect(await value, 17);
    expect(t.takeException(), isNull);
  });
}
