import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/appearance.dart';
import 'package:onagents/auth/login_page.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'local_test.dart' show MemoryLink, fixture;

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
    'dark login page renders at large text without changing artwork',
    (tester) async {
      await _loadEvidenceFonts(tester);
      await tester.binding.setSurfaceSize(const Size(390, 1100));
      tester.platformDispatcher.textScaleFactorTestValue = 1.7;
      addTearDown(() => tester.binding.setSurfaceSize(null));
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final session = LocalSession(
        MemoryLink(fixture(null), running: false),
        requireDeviceOnly: true,
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: const ValueKey('theme-login-frame'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildTheme(),
            darkTheme: buildTheme(dark: true),
            themeMode: ThemeMode.dark,
            builder: (context, child) {
              setDesignDarkMode(
                Theme.of(context).brightness == Brightness.dark,
              );
              return child!;
            },
            home: LoginPage(
              session: session,
              phase: LoginPhase.ready,
              problem: null,
              onLogin: () {},
              onCancel: () {},
              onRetry: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(LoginPage), findsOneWidget);
      expect(
        Theme.of(tester.element(find.byType(LoginPage))).brightness,
        Brightness.dark,
      );
      expect(find.bySemanticsLabel('使用 GitHub 登录'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final loginAction = find.text('使用 GitHub 登录');
      await tester.scrollUntilVisible(
        loginAction,
        140,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(loginAction).dy, lessThan(1100));
      await tester.runAsync(() async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('theme-login-frame')),
        );
        final image = await boundary.toImage(pixelRatio: 1.5);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        final evidence = Directory('/private/tmp/oa31-work/evidence');
        await evidence.create(recursive: true);
        await File(
          '${evidence.path}/theme-login-dark.png',
        ).writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
      session.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('production selector changes theme with keyboard and semantics', (
    tester,
  ) async {
    await _loadEvidenceFonts(tester);
    await tester.binding.setSurfaceSize(const Size(390, 820));
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    await tester.pumpWidget(const _ThemeHarness());
    final semanticsHandle = tester.ensureSemantics();
    await tester.pump();
    expect(
      Theme.of(tester.element(find.byType(Scaffold))).brightness,
      Brightness.dark,
    );
    expect(find.bySemanticsLabel('跟随系统'), findsOneWidget);
    expect(find.bySemanticsLabel('浅色'), findsOneWidget);
    expect(find.bySemanticsLabel('深色'), findsOneWidget);
    final systemChoice = tester.getSemantics(find.bySemanticsLabel('跟随系统'));
    final lightChoice = tester.getSemantics(find.bySemanticsLabel('浅色'));
    final darkChoice = tester.getSemantics(find.bySemanticsLabel('深色'));
    expect(
      systemChoice.getSemanticsData().hasAction(SemanticsAction.tap),
      isTrue,
    );
    expect(
      lightChoice.getSemanticsData().hasAction(SemanticsAction.tap),
      isTrue,
    );
    expect(
      darkChoice.getSemanticsData().hasAction(SemanticsAction.tap),
      isTrue,
    );
    final semanticsTree = tester
        .binding
        .renderViews
        .single
        .owner!
        .semanticsOwner!
        .rootSemanticsNode!
        .toStringDeep();
    expect(
      semanticsTree.indexOf('跟随系统') < semanticsTree.indexOf('浅色') &&
          semanticsTree.indexOf('浅色') < semanticsTree.indexOf('深色'),
      isTrue,
      reason: 'screen reader traversal follows the visible segment order',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(tester.binding.focusManager.primaryFocus, isNotNull);
    await tester.tap(find.text('浅色'));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.byType(Scaffold))).brightness,
      Brightness.light,
    );
    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();
    expect(find.text('选中:dark'), findsOneWidget);
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );
    expect(
      Theme.of(tester.element(find.byType(Scaffold))).brightness,
      Brightness.dark,
    );
    expect(tester.takeException(), isNull);
    await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('theme-evidence')),
      );
      final image = await boundary.toImage(pixelRatio: 1.5);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final evidence = Directory('/private/tmp/oa31-work/evidence');
      await evidence.create(recursive: true);
      await File(
        '${evidence.path}/theme-selector-dark.png',
      ).writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
    semanticsHandle.dispose();
  });

  testWidgets('large text and 320px width keep all theme choices visible', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 780);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const _ThemeHarness());
    for (final label in ['跟随系统', '浅色', '深色']) {
      expect(find.bySemanticsLabel(label), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  test('dark surface and primary text colors meet WCAG AA contrast', () {
    setDesignDarkMode(true);
    final scheme = buildTheme(dark: true).colorScheme;
    final darkSurface = const Color(0xff101815);
    expect(
      _contrast(scheme.onSurface, scheme.surface),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrast(scheme.onPrimary, scheme.primary),
      greaterThanOrEqualTo(4.5),
    );
    expect(_contrast(body, darkSurface), greaterThanOrEqualTo(4.5));
    expect(_contrast(subtle, darkSurface), greaterThanOrEqualTo(4.5));
    setDesignDarkMode(false);
  });
}

Future<void> _loadEvidenceFonts(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (final (family, key) in [
      ('Roboto', 'OA_TEST_FONT'),
      ('MaterialIcons', 'OA_TEST_MATERIAL_ICONS'),
      ('packages/lucide_icons_flutter/Lucide', 'OA_TEST_LUCIDE'),
    ]) {
      final path = Platform.environment[key];
      if (path == null) continue;
      final loader = FontLoader(family)
        ..addFont(File(path).readAsBytes().then(ByteData.sublistView));
      await loader.load();
    }
  });
}

class _ThemeHarness extends StatefulWidget {
  const _ThemeHarness();
  @override
  State<_ThemeHarness> createState() => _ThemeHarnessState();
}

class _ThemeHarnessState extends State<_ThemeHarness> {
  ThemeMode mode = ThemeMode.system;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    key: const ValueKey('theme-evidence'),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      darkTheme: buildTheme(dark: true),
      themeMode: mode,
      builder: (context, child) {
        setDesignDarkMode(Theme.of(context).brightness == Brightness.dark);
        return child!;
      },
      home: Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('选中:${mode.name}'),
              ThemeModeSelector(
                value: mode,
                onChanged: (value) => setState(() => mode = value),
              ),
            ],
          ),
        ),
      ),
    ),
  );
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
