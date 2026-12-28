import 'package:flutter/material.dart' hide Step;
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_chat/onagents_chat.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';

void main() {
  testWidgets('draft timeline is collapsed and isolated to its version', (
    tester,
  ) async {
    final task = Task(
      step: Step.WRITE,
      turns: [Turn(step: Step.ANSWER, text: 'runtime-only-answer')],
    );
    final draft = Draft(
      version: 7,
      turns: [Turn(step: Step.QUESTION, text: 'draft-seven-question')],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TeamTimeline(task: task, draft: draft),
        ),
      ),
    );

    expect(find.text('小组交流 · v7'), findsOneWidget);
    expect(find.text('0 段原文 · 0 轮核对'), findsOneWidget);
    expect(find.text('draft-seven-question'), findsNothing);
    expect(find.text('runtime-only-answer'), findsNothing);
    await tester.tap(find.text('小组交流 · v7'));
    await tester.pumpAndSettle();
    expect(find.text('draft-seven-question'), findsOneWidget);
    expect(find.text('runtime-only-answer'), findsNothing);
    expect(find.text('正在撰写。'), findsNothing);
  });

  testWidgets('runtime timeline starts expanded and shows source basename', (
    tester,
  ) async {
    final task = Task(
      team: Team(
        editor: Member(name: '编辑'),
        researcher: Member(name: '知秋'),
        reviewer: Member(name: '言舟'),
      ),
      sources: [Source(path: '/private/approved/notes.md')],
      step: Step.COLLECT,
      turns: [
        Turn(
          step: Step.COLLECT,
          citations: [Citation(file: 1, line: 23, quote: '从批准资料摘录的事实。')],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TeamTimeline(task: task)),
      ),
    );

    expect(find.text('notes.md · 第 23 行'), findsOneWidget);
    expect(find.text('从批准资料摘录的事实。'), findsOneWidget);
    expect(find.text('/private/approved/notes.md'), findsNothing);
    expect(find.text('知秋'), findsOneWidget);
    expect(find.text('当前步骤 · 资料摘录'), findsOneWidget);
  });

  testWidgets('fits 350px width and does not render WRITE turn text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(350, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final task = Task(
      step: Step.WRITE,
      turns: [Turn(step: Step.WRITE, text: 'must-not-be-rendered-as-chat')],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(10),
            child: TeamTimeline(task: task),
          ),
        ),
      ),
    );

    expect(find.text('正在撰写。'), findsOneWidget);
    expect(find.text('must-not-be-rendered-as-chat'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
