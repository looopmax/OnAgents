import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_ui/onagents_ui.dart';

void main() {
  testWidgets('small panel keeps a long title and focused form reachable', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 400);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final keyboard = ValueNotifier<double>(0);
    addTearDown(keyboard.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => ValueListenableBuilder<double>(
          valueListenable: keyboard,
          builder: (context, bottom, _) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              viewInsets: EdgeInsets.only(bottom: bottom),
              textScaler: const TextScaler.linear(2.5),
            ),
            child: child!,
          ),
        ),
        home: const Scaffold(),
      ),
    );
    const title = '为书房中的工作电脑设置一个便于识别的设备名称';
    final result = panel<void>(
      t.element(find.byType(Scaffold)),
      title,
      const Column(
        children: [
          Text('输入一个名称，以便在同账号设备目录中找到它。'),
          TextField(),
          Text('此处为完整表单最后一行'),
        ],
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    final field = find.byType(TextField);
    await t.ensureVisible(field);
    await t.enterText(field, '保留文字');
    keyboard.value = 200;
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    final close = find.byTooltip('关闭');
    expect(close.hitTestable(), findsOneWidget);
    expect(
      t.getRect(find.text(title)).right,
      lessThanOrEqualTo(t.getRect(close).left),
    );
    final titleViewport = find.ancestor(
      of: find.text(title),
      matching: find.byType(SingleChildScrollView),
    );
    final before = t.getTopLeft(find.text(title)).dy;
    await t.drag(titleViewport, const Offset(0, -450));
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text(title)).dy, lessThan(before));
    expect(
      t.getRect(find.text(title)).bottom,
      lessThanOrEqualTo(t.getRect(titleViewport).bottom + 1),
    );
    await t.ensureVisible(field);
    await t.pumpAndSettle();
    expect(field.hitTestable(), findsOneWidget);
    expect(
      t.getRect(field).top,
      greaterThanOrEqualTo(t.getRect(titleViewport).bottom),
    );
    expect(t.getRect(field).bottom, lessThanOrEqualTo(200));
    expect(find.text('保留文字'), findsOneWidget);
    await t.ensureVisible(find.text('此处为完整表单最后一行'));
    await t.pumpAndSettle();
    expect(t.getRect(find.text('此处为完整表单最后一行')).bottom, lessThanOrEqualTo(200));
    await t.tap(close);
    await t.pumpAndSettle();
    await result;
  });

  testWidgets(
    'a panel keeps its input when iOS briefly reports a negative keyboard inset',
    (t) async {
      final insets = ValueNotifier<EdgeInsets>(
        const EdgeInsets.only(bottom: 300),
      );
      addTearDown(insets.dispose);
      await t.pumpWidget(
        MaterialApp(
          builder: (context, child) => ValueListenableBuilder<EdgeInsets>(
            valueListenable: insets,
            builder: (context, value, _) => MediaQuery(
              data: MediaQuery.of(context).copyWith(viewInsets: value),
              child: child!,
            ),
          ),
          home: const Scaffold(),
        ),
      );
      final result = panel<void>(
        t.element(find.byType(Scaffold)),
        '新目标',
        const TextField(),
      );
      await t.pumpAndSettle();
      final padding = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(AnimatedPadding),
      );
      double bottom() => t
          .widget<AnimatedPadding>(padding.first)
          .padding
          .resolve(TextDirection.ltr)
          .bottom;
      expect(bottom(), 324);
      await t.enterText(find.byType(TextField), '保留输入');
      // In a keyboard transition only 20 points can remain inside Dialog.
      // Keep the editor mounted and focused even in that frame.
      final editor = t.state<EditableTextState>(find.byType(EditableText));
      insets.value = const EdgeInsets.only(bottom: 532);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(bottom(), 556);
      expect(editor.mounted, isTrue);
      expect(editor.widget.focusNode.hasFocus, isTrue);
      expect(find.text('保留输入'), findsOneWidget);
      insets.value = const EdgeInsets.only(bottom: -40);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(bottom(), 24);
      expect(find.text('保留输入'), findsOneWidget);
      insets.value = const EdgeInsets.only(bottom: 300);
      await t.pumpAndSettle();
      expect(bottom(), 324);
      expect(find.text('保留输入'), findsOneWidget);
      await t.tap(find.byTooltip('关闭'));
      await t.pumpAndSettle();
      await result;
    },
  );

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
