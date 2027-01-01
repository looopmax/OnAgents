import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/workspace/controller.dart';
import 'package:onagents/workspace/thread.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';

class _Transport implements LocalTransport {
  @override
  Future<void> start() async {}

  @override
  Future<Reply> request(Command command) =>
      Future.error(const HarnessUnavailable());
}

class _Workspace extends WorkspaceController {
  _Workspace()
    : super(LocalSession(_Transport()), const GitHubAccount('u', 'User', 'u')) {
    selected = book.thread = 'group/g';
    book.agents.addAll([
      for (final name in ['编辑', '审校'])
        ChatAgent(
          id: name,
          member: Member(name: name),
        ),
    ]);
    book.groups.add(
      ChatGroup(
        id: 'g',
        name: '周报组',
        agentIds: ['编辑', '审校'],
        lead: '编辑',
        revision: 1,
      ),
    );
    book.supportsGoalReview = true;
  }

  @override
  bool get online => true;
  @override
  bool get ready => true;
  @override
  bool agentReady(ChatAgent? value) => true;
  @override
  void editDraft(String text) => book.draft = text;

  VoidCallback? beforeAck;
  void refreshView() => notifyListeners();

  @override
  Future<bool> startGoal(
    String objective, {
    bool allowConsult = false,
    InferenceRunLimits? limits,
  }) async {
    book.goal = ChatGoal(id: 'new', objective: objective);
    beforeAck?.call();
    return true;
  }

  @override
  Future<bool> prepareGoal(
    String objective,
    GoalOptions options, {
    InferenceRunLimits? limits,
    bool allowConsult = false,
  }) async {
    book.review = GoalReview(id: 'review');
    return true;
  }

  @override
  void dispose() {
    super.dispose();
    session.dispose();
  }
}

void main() {
  final input = find.byKey(const ValueKey('message-input'));
  final objective = find.byKey(const ValueKey('goal-objective'));
  final start = find.byKey(const ValueKey('start-goal'));
  const message = '  核对本周进度并标注来源  ';

  Future<void> tap(WidgetTester t, Finder button) async {
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    await t.tap(button);
    await t.pumpAndSettle();
  }

  Future<_Workspace> open(
    WidgetTester t, {
    String text = message,
    bool direct = false,
  }) async {
    final state = _Workspace();
    if (direct) {
      state.group!.agentIds.removeLast();
      state.book.supportsGoalControls = true;
    }
    addTearDown(state.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ThreadPane(state: state, models: () {}),
        ),
      ),
    );
    expect(find.text('发送只记录，@ 成员可获得回复'), findsOneWidget);
    await t.enterText(input, text);
    await t.pumpAndSettle();
    await tap(t, find.text(direct ? '交给成员' : '交给团队'));
    expect(t.widget<TextField>(objective).controller!.text, text);
    expect(state.goal, isNull);
    return state;
  }

  test('单成员仅允许本机群中的本机智能体直接交付', () {
    final state = _Workspace();
    addTearDown(state.dispose);
    final group = state.group!;
    expect(state.isDirectGoalGroup, isFalse);
    expect(state.canStartGoal, isTrue);
    group.agentIds.removeLast();
    expect(state.canStartGoal, isTrue);
    expect(state.isDirectGoalGroup, isTrue);
    group.homeDeviceId = 'shared';
    expect(state.supportsGroupGoal, isFalse);
    group.homeDeviceId = '';
    group.agentIds[0] = 'remote/other';
    expect(state.supportsGroupGoal, isFalse);
    group.agentIds[0] = 'missing';
    expect(state.supportsGroupGoal, isFalse);
  });

  testWidgets('单成员草稿直接交付一次，不提供分工、求助或额外提问', (t) async {
    final state = await open(t, direct: true);
    expect(find.text('预计调用：1 次'), findsOneWidget);
    expect(find.byKey(const ValueKey('goal-consult')), findsNothing);
    expect(find.byKey(const ValueKey('goal-ask-local')), findsNothing);
    expect(find.text('开始执行'), findsOneWidget);
    await tap(t, start);
    expect(state.goal?.objective, message.trim());
    expect(state.draft, isEmpty);
  });

  testWidgets('单成员引用资料仍需审核，草稿保留至确认', (t) async {
    final state = await open(t, direct: true);
    await tap(t, find.byKey(const ValueKey('goal-recall')));
    await tap(t, start);
    expect(state.review?.id, 'review');
    expect(state.draft, message);
    expect(state.goal, isNull);
  });

  testWidgets('原稿确认提交后清空输入与会话草稿', (t) async {
    final state = await open(t);
    await tap(t, start);
    expect(state.goal?.objective, message.trim());
    expect(state.draft, isEmpty);
    expect(t.widget<TextField>(input).controller!.text, isEmpty);
  });

  testWidgets('超长草稿完整带入，取消不截断原稿', (t) async {
    final text = '文' * 601;
    final state = await open(t, text: text);
    expect(t.widget<FilledButton>(start).onPressed, isNull);
    await tap(t, find.text('取消'));
    expect(state.draft, text);
    expect(t.widget<TextField>(input).controller!.text, text);
  });

  testWidgets('准备审核保留原稿', (t) async {
    final state = await open(t);
    await tap(t, find.byKey(const ValueKey('goal-ask-local')));
    await tap(t, start);
    expect(state.review?.id, 'review');
    expect(state.draft, message);
    expect(t.widget<TextField>(input).controller!.text, message);
  });

  testWidgets('目标改写后保留未提交的原文', (t) async {
    final state = await open(t);
    await t.enterText(objective, '只核对风险');
    await t.pumpAndSettle();
    await tap(t, start);
    expect(state.goal?.objective, '只核对风险');
    expect(state.draft, message);
  });

  testWidgets('提交期间切到同文草稿的另一个群，不清空新群', (t) async {
    final state = await open(t);
    state.beforeAck = () {
      state.selected = state.book.thread = 'group/other';
      state.book.groups.add(ChatGroup(id: 'other', revision: 1));
    };
    await tap(t, start);
    expect(state.draft, message);
  });

  testWidgets('提交期间收到新草稿，不覆盖同步结果', (t) async {
    final state = await open(t);
    state.beforeAck = () => state.editDraft('下一项任务');
    await tap(t, start);
    expect(state.draft, '下一项任务');
  });

  testWidgets('窄屏恢复草稿后能交给团队，冲突时不允许转交', (t) async {
    await t.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final state = _Workspace();
    addTearDown(state.dispose);
    state.book.chatResume = ChatResumeView();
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
    state.book.draft = message;
    state.refreshView();
    await t.pumpAndSettle();
    final team = find.byWidgetPredicate(
      (w) => w is IconButton && w.tooltip == '交给团队',
    );
    expect(t.widget<IconButton>(team).onPressed, isNotNull);
    state.book.chatResume.conflicts.add(ResumeConflict(kind: 'draft'));
    state.refreshView();
    await t.pumpAndSettle();
    expect(t.widget<IconButton>(team).onPressed, isNull);
    expect(t.widget<TextField>(input).controller!.text, message);
  });
}
