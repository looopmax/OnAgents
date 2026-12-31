import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/local/page.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

class _ApprovalLink implements LocalTransport {
  _ApprovalLink(this.snapshot);
  Snapshot snapshot;
  final commands = <Command>[];

  @override
  Future<void> start() async {}

  @override
  Future<Reply> request(Command command) async {
    commands.add(command);
    if (command.operation == Operation.DECLINE) {
      snapshot.selected.row.stage = Stage.DECLINED;
    } else if (command.operation == Operation.APPROVE) {
      snapshot.selected.row.stage = Stage.RUNNING;
      snapshot.busyTask = snapshot.selected.row.id;
    } else if (command.operation == Operation.CANCEL) {
      snapshot.selected.row.stage = Stage.CANCELLED;
    }
    return Reply(version: protocolVersion, snapshot: snapshot.deepCopy());
  }
}

Snapshot _fixture(Stage stage) {
  final member = Member(name: '审批发起者小棠', instructions: '核对本周发布计划。');
  final row = TaskRow(
    id: 71,
    revision: 4,
    goal: '整理本周发布计划',
    stage: stage,
    memberName: member.name,
    created: 1,
  );
  final task = Task(
    row: row,
    member: member,
    sources: [Source(path: '/资料/发布计划.md', bytes: 620)],
    tools: TaskTools(calculation: true, documents: true),
    drafts: stage == Stage.REVIEW ? [Draft(version: 1, text: '计划已整理')] : [],
  );
  if (stage == Stage.REVIEW) {
    task.toolEvents.add(
      ToolEvent(
        kind: ToolKind.FIND_IN_DOCUMENT,
        outcome: ToolOutcome.TOOL_SUCCEEDED,
        document: 1,
        attempt: 1,
        created: 2,
        elapsedMs: 18,
      ),
    );
  }
  return Snapshot(
    capabilities: HostCapabilities(inference: true),
    member: member,
    model: Model(engine: true, stage: InstallStage.READY, name: '本机模型'),
    total: 1,
    history: [row],
    busyTask: stage == Stage.RUNNING ? row.id : 0,
    activityId: stage == Stage.RUNNING ? 'activity-71' : '',
    apiDefault: true,
    taskRecipient: TaskRecipient(
      binding: 'approval-destination-v1',
      label: 'https://receiver.example.test',
      external: true,
    ),
    selected: task,
  );
}

Future<void> _show(WidgetTester tester, _ApprovalLink link, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: LocalPage(transport: link),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder.first);
  await tester.tap(finder.first);
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  for (final size in [const Size(390, 790), const Size(1320, 860)]) {
    testWidgets('本机资料审批与工具记录在 $size 可见并可操作', (tester) async {
      final waiting = _ApprovalLink(_fixture(Stage.WAITING));
      await _show(tester, waiting, size);

      expect(find.text('整理本周发布计划'), findsWidgets);
      expect(find.text('审批发起者小棠'), findsWidgets);
      expect(find.text('申请读取资料'), findsOneWidget);
      expect(find.text('发布计划.md'), findsWidgets);
      expect(
        find.textContaining('接收方 · https://receiver.example.test'),
        findsOneWidget,
      );
      expect(find.textContaining('只允许本轮生成'), findsOneWidget);
      expect(find.textContaining('最多调用 4 次工具'), findsOneWidget);
      expect(find.text('拒绝'), findsOneWidget);
      expect(find.text('允许本次'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _tap(tester, find.text('拒绝'));
      final decline = waiting.commands.lastWhere(
        (command) => command.operation == Operation.DECLINE,
      );
      expect(decline.operation, Operation.DECLINE);
      expect(waiting.snapshot.selected.row.stage, Stage.DECLINED);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());

      final allow = _ApprovalLink(_fixture(Stage.WAITING));
      await _show(tester, allow, size);
      await _tap(tester, find.text('允许本次'));
      final approval = allow.commands.lastWhere(
        (command) => command.operation == Operation.APPROVE,
      );
      expect(approval.expectedRecipient, 'approval-destination-v1');
      expect(allow.snapshot.selected.row.stage, Stage.RUNNING);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());

      final running = _ApprovalLink(_fixture(Stage.RUNNING));
      await _show(tester, running, size);
      await _tap(tester, find.text('取消任务'));
      expect(find.text('确认取消'), findsOneWidget);
      await _tap(tester, find.text('确认取消'));
      expect(
        running.commands.any(
          (command) => command.operation == Operation.CANCEL,
        ),
        isTrue,
      );
      expect(running.snapshot.selected.row.stage, Stage.CANCELLED);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());

      final review = _ApprovalLink(_fixture(Stage.REVIEW));
      await _show(tester, review, size);
      if (size.width < 900) {
        await _tap(tester, find.textContaining('任务详情 · '));
      }
      expect(find.byKey(const ValueKey('local-tool-history')), findsOneWidget);
      expect(find.text('查找关键词 · 资料 1 · 完成'), findsOneWidget);
      expect(find.textContaining('18 ms'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
