import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/workspace/controller.dart';
import 'package:onagents/workspace/thread.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';

class _Transport implements LocalTransport {
  final view = ConversationView(
    thread: 'agent/writer',
    agents: [
      ChatAgent(
        id: 'writer',
        revision: 3,
        member: Member(name: '编辑'),
      ),
    ],
    supportsGoalReview: true,
    supportsGoalControls: true,
  );
  final sent = <ConversationCommand>[];
  @override
  Future<void> start() async {}
  @override
  Future<Reply> request(Command command) async {
    final op = command.conversation;
    sent.add(op);
    switch (op.action) {
      case ConversationAction.START_GOAL:
        view.goal = ChatGoal(
          id: command.commandId,
          objective: op.text,
          groupRevision: 3,
          generation: 2,
          state: GoalState.GOAL_SUCCEEDED,
          steps: [GoalStep(memberId: 'writer', name: '编辑', resultSeq: 2)],
          editions: [GoalEdition(body: '初稿', resultSeq: 2)],
        );
      case ConversationAction.REVISE_GOAL:
        view.goal.editions.add(
          GoalEdition(body: '改稿', request: op.text, resultSeq: 4),
        );
      case ConversationAction.ACCEPT_GOAL:
        view.goal.accepted = true;
      default:
        throw StateError('Unexpected action: ${op.action}');
    }
    return Reply(version: protocolVersion, conversation: view.deepCopy());
  }
}

class _Workspace extends WorkspaceController {
  _Workspace(_Transport transport)
    : super(LocalSession(transport), const GitHubAccount('u', 'User', 'u')) {
    book = transport.view.deepCopy();
    selected = book.thread;
    loaded = true;
  }
  @override
  bool get online => loaded;
  @override
  bool agentReady(ChatAgent? value) => true;
  @override
  void editDraft(String text) => book.draft = text;
  @override
  void dispose() {
    super.dispose();
    session.dispose();
  }
}

void main() {
  Future<void> tap(WidgetTester t, Finder target) async {
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  testWidgets('本机私聊发起、修改、核查和验收全部使用同一私聊线程', (t) async {
    final transport = _Transport();
    final state = _Workspace(transport);
    addTearDown(state.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: state,
            builder: (_, _) => ThreadPane(state: state, models: () {}),
          ),
        ),
      ),
    );
    await t.enterText(find.byKey(const ValueKey('message-input')), '核对来源');
    await t.pumpAndSettle();
    await tap(t, find.text('提交目标'));
    expect(find.text('预计调用：1 次'), findsOneWidget);
    expect(find.byKey(const ValueKey('goal-recall')), findsNothing);
    expect(find.byKey(const ValueKey('goal-consult')), findsNothing);
    await tap(t, find.byKey(const ValueKey('start-goal')));
    expect(state.goal?.objective, '核对来源');
    expect(state.draft, isEmpty);
    final result = find.byKey(const ValueKey('goal-result'));
    await tap(t, result);
    await tap(t, find.text('修改成果'));
    await t.enterText(find.byKey(const ValueKey('revision-request')), '精简');
    await t.pumpAndSettle();
    await tap(t, find.text('提交修改'));
    expect(transport.sent.last.goalVersion, 1);
    expect(state.goal?.editions.length, 2);
    final original = state.goal!.id;
    await tap(t, result);
    await tap(t, find.text('重新核查'));
    await t.enterText(find.byKey(const ValueKey('recheck-request')), '核对时间');
    await t.pumpAndSettle();
    await tap(t, find.text('编辑核查目标'));
    await tap(t, find.byKey(const ValueKey('start-goal')));
    expect(state.goal?.objective, startsWith('【重新核查 $original 第 2 版】'));
    await tap(t, result);
    await tap(t, find.text('验收第 1 版'));
    expect(state.goal?.accepted, isTrue);
    expect(transport.sent.map((c) => c.action), [
      ConversationAction.START_GOAL,
      ConversationAction.REVISE_GOAL,
      ConversationAction.START_GOAL,
      ConversationAction.ACCEPT_GOAL,
    ]);
    expect(
      transport.sent.every(
        (op) =>
            op.thread == 'agent/writer' &&
            !op.allowConsult &&
            !op.hasFactSelection(),
      ),
      isTrue,
    );
    expect(state.book.groups, isEmpty);
  });

  test('拒绝远端、切换会话、私聊求助和旧智能体版本的操作', () async {
    final transport = _Transport();
    final state = _Workspace(transport);
    addTearDown(state.dispose);
    expect(await state.startGoal('测试', allowConsult: true), isFalse);
    expect(state.canPrepareGoal, isFalse);
    expect(await state.startGoal('测试'), isTrue);
    state.agent!.revision++;
    expect(state.canDecideGoal(state.selected, state.goal!.id, 1), isFalse);
    state.selected = 'remote/other';
    expect(state.goal, isNull);
    expect(state.canStartGoal, isFalse);
    expect(transport.sent.length, 1);
  });
}
