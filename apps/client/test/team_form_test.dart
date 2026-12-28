import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/local/team_form.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';

void main() {
  Future<void> openForm(
    WidgetTester tester, {
    Team? current,
    Set<String> takenNames = const {},
    ValueChanged<Team?>? onResult,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final result = await teamForm(
                  context,
                  editor: Member(
                    name: '林简',
                    instructions: '使用摘录和问答撰写清楚的内容。',
                    avatar: 0,
                  ),
                  current: current,
                  takenNames: takenNames,
                );
                onResult?.call(result);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'a new team suggests an unused name and catches duplicates in place',
    (tester) async {
      await openForm(tester, takenNames: {'协作小组', '协作小组 2'});
      expect(find.text('协作小组 3'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(1), '我的编辑');
      await tester.enterText(find.byType(TextField).first, ' 协作小组 2 ');
      await tester.pumpAndSettle();
      expect(find.text('这个小组名已被使用'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '保存配置'))
            .onPressed,
        isNull,
      );
      await tester.enterText(find.byType(TextField).first, '资料整理');
      await tester.pumpAndSettle();
      expect(find.text('我的编辑'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '保存配置'))
            .onPressed,
        isNotNull,
      );
    },
  );

  testWidgets('saves a configured three role team', (tester) async {
    Team? saved;
    await openForm(tester, onResult: (value) => saved = value);
    expect(find.text('创建本机小组'), findsOneWidget);
    expect(find.text('协作小组'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(0), '研究小组');
    await tester.enterText(find.byType(TextField).at(1), '编辑甲');
    await tester.enterText(find.byType(TextField).at(2), '摘录来源并整理事实');
    await tester.ensureVisible(find.text('保存配置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存配置'));
    await tester.pumpAndSettle();
    expect(saved, isNotNull);
    expect(saved!.name, '研究小组');
    expect(saved!.editor.name, '编辑甲');
    expect(saved!.researcher.name, '知秋');
    expect(saved!.reviewer.name, '言舟');
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('rejects duplicate names and empty role details', (tester) async {
    await openForm(tester);
    await tester.enterText(find.byType(TextField).at(1), '同名');
    await tester.enterText(find.byType(TextField).at(2), '可用职责');
    await tester.enterText(find.byType(TextField).at(3), '同名');
    await tester.enterText(find.byType(TextField).at(4), '可用职责');
    await tester.pumpAndSettle();
    expect(find.text('三个角色名字需各不相同'), findsWidgets);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '保存配置'))
          .onPressed,
      isNull,
    );
    await tester.enterText(find.byType(TextField).at(3), '知秋');
    await tester.enterText(find.byType(TextField).at(4), '   ');
    await tester.pumpAndSettle();
    expect(find.text('请填写职责'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '保存配置'))
          .onPressed,
      isNull,
    );
  });

  testWidgets('cancel leaves the supplied team unchanged', (tester) async {
    final original = Team(
      id: 17,
      revision: 4,
      name: '旧组',
      editor: Member(name: '甲', instructions: '写作', avatar: 1),
      researcher: Member(name: '乙', instructions: '找事实', avatar: 2),
      reviewer: Member(name: '丙', instructions: '核对事实', avatar: 3),
    );
    final before = original.writeToBuffer();
    await openForm(tester, current: original);
    await tester.enterText(find.byType(TextField).at(0), '改过的名字');
    await tester.ensureVisible(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(original.writeToBuffer(), before);
  });

  testWidgets('fits a narrow viewport and allows scrolling', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await openForm(tester);
    expect(find.text('创建本机小组'), findsOneWidget);
    expect(find.text('保存配置'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
