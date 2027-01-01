import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_ui/onagents_ui.dart';

void main() {
  for (final dark in [false, true]) {
    test('reading colors remain legible on grouped surfaces (dark=$dark)', () {
      setDesignDarkMode(dark);
      addTearDown(() => setDesignDarkMode(false));
      final scheme = buildTheme(dark: dark).colorScheme;
      for (final bg in [scheme.surface, surface, paper]) {
        for (final fg in [ink, body, subtle, muted, teal, danger]) {
          final a = fg.computeLuminance() + .05;
          final b = bg.computeLuminance() + .05;
          expect(
            a > b ? a / b : b / a,
            greaterThanOrEqualTo(4.5),
            reason: '$fg against $bg',
          );
        }
      }
    });
  }

  testWidgets('status label wraps without losing its dot at large text', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Center(
            child: SizedBox(width: 144, child: Label('等待设备重新连接', dot: true)),
          ),
        ),
      ),
    );
    expect(t.takeException(), isNull);
    expect(t.getSize(find.byType(Label)).height, greaterThan(48));
    expect(
      t.getRect(find.byType(Dot)).right,
      lessThan(t.getRect(find.text('等待设备重新连接')).left),
    );
  });
}
