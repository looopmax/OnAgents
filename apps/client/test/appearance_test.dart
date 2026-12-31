import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/appearance.dart';
import 'package:onagents_ui/onagents_ui.dart';

void main() {
  test('theme choice survives an application restart', () async {
    final directory = await Directory.systemTemp.createTemp('onagents-theme-');
    addTearDown(() => directory.delete(recursive: true));
    final first = AppAppearance();
    await first.load(root: directory);
    expect(first.mode, ThemeMode.system);
    await first.setMode(ThemeMode.dark, root: directory);

    final restarted = AppAppearance(initial: ThemeMode.light);
    await restarted.load(root: directory);
    expect(restarted.mode, ThemeMode.dark);
  });

  testWidgets(
    'appearance control keeps readable names and fits at large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 780);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      var mode = ThemeMode.system;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          darkTheme: buildTheme(dark: true),
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: Center(
                child: SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: ThemeMode.system, label: Text('跟随系统')),
                    ButtonSegment(value: ThemeMode.light, label: Text('浅色')),
                    ButtonSegment(value: ThemeMode.dark, label: Text('深色')),
                  ],
                  selected: {mode},
                  onSelectionChanged: (value) =>
                      setState(() => mode = value.first),
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.bySemanticsLabel('跟随系统'), findsOneWidget);
      expect(find.bySemanticsLabel('浅色'), findsOneWidget);
      expect(find.bySemanticsLabel('深色'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test('dark surface and primary text colors meet WCAG AA contrast', () {
    final scheme = buildTheme(dark: true).colorScheme;
    expect(
      _contrast(scheme.onSurface, scheme.surface),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrast(scheme.onPrimary, scheme.primary),
      greaterThanOrEqualTo(4.5),
    );
  });
}

double _contrast(Color a, Color b) {
  final l1 = _luminance(a), l2 = _luminance(b);
  final high = l1 > l2 ? l1 : l2;
  final low = l1 > l2 ? l2 : l1;
  return (high + .05) / (low + .05);
}

double _luminance(Color color) {
  double channel(int value) {
    final c = value / 255;
    return c <= .04045
        ? c / 12.92
        : math.pow((c + .055) / 1.055, 2.4).toDouble();
  }

  return .2126 * channel((color.r * 255).round()) +
      .7152 * channel((color.g * 255).round()) +
      .0722 * channel((color.b * 255).round());
}
