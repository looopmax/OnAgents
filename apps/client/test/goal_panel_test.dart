import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/workspace/controller.dart';
import 'package:onagents/workspace/goal_panel.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';

class _Transport implements LocalTransport {
  @override
  Future<void> start() async {}

  @override
  Future<Reply> request(Command command) =>
      Future.error(const HarnessUnavailable());
}

class _State extends WorkspaceController {
  _State()
    : super(
        LocalSession(_Transport()),
        const GitHubAccount('u', 'User', 'user'),
      );

  final roster = <ChatAgent>[
    ChatAgent(
      id: 'a',
      member: Member(name: '阿墨'),
      role: '本机',
    ),
    ChatAgent(
      id: 'remote/b',
      member: Member(name: '小芽'),
      role: '平板',
    ),
    ChatAgent(
      id: 'remote/c',
      member: Member(name: '青禾'),
      role: '笔记本',
    ),
  ];
  ChatGroup? selectedGroup = ChatGroup(
    id: 'g',
    name: '协作组',
    agentIds: ['a', 'remote/b', 'remote/c'],
    lead: 'remote/b',
  );
  ChatGoal? activeGoal;
  bool allowStart = true;
  bool allowStop = true;
  String? started;

  void updateGoal(ChatGoal goal) {
    activeGoal = goal;
    notifyListeners();
  }

  @override
  ChatGroup? get group => selectedGroup;
  @override
  ChatGoal? get goal => activeGoal;
  @override
  bool get canStartGoal => allowStart;
  @override
  bool get canStopGoal => allowStop;
  @override
  ChatAgent? findAgent(String id) =>
      roster.where((agent) => agent.id == id).firstOrNull;
  @override
  String memberDeviceLabel(String id) => switch (id) {
    'a' => '本机',
    'remote/b' => '平板',
    'remote/c' => '笔记本',
    _ => '其他设备',
  };
  @override
  bool memberOnline(String id) => id != 'remote/c';
  @override
  Future<bool> startGoal(String objective) async {
    started = objective;
    return true;
  }

  @override
  Future<bool> stopGoal() async => true;

  @override
  void dispose() {
    super.dispose();
    session.dispose();
  }
}

void main() {
  testWidgets('编辑器展示预算与权限说明，只在确认后启动', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = _State();
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => editGoal(context, state),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.textContaining('调用预算：4 次'), findsOneWidget);
    expect(find.textContaining('平板'), findsWidgets);
    expect(find.textContaining('不授予工具或文件权限'), findsOneWidget);
    expect(state.started, isNull);
    expect(tester.takeException(), isNull);

    await tester.enterText(
      find.byKey(const ValueKey('goal-objective')),
      '汇总本周进展',
    );
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('start-goal')));
    await tester.tap(find.byKey(const ValueKey('start-goal')));
    await tester.pumpAndSettle();
    expect(state.started, '汇总本周进展');
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏进度条可展开查看分工和失败状态', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = _State()
      ..activeGoal = ChatGoal(
        id: 'goal',
        objective: '整理资料并汇总重点',
        state: GoalState.GOAL_FAILED,
        current: 1,
        error: '成员响应失败',
        steps: [
          GoalStep(
            name: '规划',
            role: GoalRole.GOAL_PLAN,
            resultSeq: 1,
            assignment: '列出重点',
          ),
          GoalStep(
            name: '汇总',
            role: GoalRole.GOAL_SYNTHESIZE,
            assignment: '合并结果',
          ),
        ],
      )
      ..selected = 'group/g';
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GoalProgress(state: state, compact: true)),
      ),
    );
    expect(find.byKey(const ValueKey('goal-progress')), findsOneWidget);
    expect(find.textContaining('失败'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('分工'));
    await tester.pumpAndSettle();
    expect(find.text('协作分工'), findsOneWidget);
    expect(find.textContaining('已完成'), findsOneWidget);
    expect(find.textContaining('失败'), findsWidgets);
    expect(find.textContaining('成员响应失败'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('中止状态能在分工中说明', (tester) async {
    final state = _State()
      ..activeGoal = ChatGoal(
        id: 'goal',
        objective: '完成汇总',
        state: GoalState.GOAL_STOPPED,
        current: 1,
        steps: [
          GoalStep(
            name: '小芽',
            memberId: 'remote/b',
            role: GoalRole.GOAL_PLAN,
            resultSeq: 1,
          ),
          GoalStep(
            name: '青禾',
            memberId: 'remote/c',
            role: GoalRole.GOAL_CONTRIBUTE,
          ),
          GoalStep(name: '阿墨', memberId: 'a', role: GoalRole.GOAL_SYNTHESIZE),
        ],
      )
      ..selected = 'group/g';
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GoalProgress(state: state, compact: false)),
      ),
    );
    await tester.tap(find.text('查看分工'));
    await tester.pumpAndSettle();
    expect(find.textContaining('已中止'), findsWidgets);
    expect(find.textContaining('小芽 · 平板'), findsOneWidget);
    expect(find.textContaining('已中止'), findsWidgets);
    expect(find.textContaining('阿墨 · 本机'), findsOneWidget);
    expect(find.textContaining('未执行'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('分工详情跟随同一目标更新，切换目标后隐藏新目标内容', (tester) async {
    final state = _State()
      ..selected = 'group/g'
      ..activeGoal = ChatGoal(
        id: 'goal-one',
        objective: '原目标',
        state: GoalState.GOAL_ACTIVE,
        steps: [
          GoalStep(name: '小芽', memberId: 'remote/b', role: GoalRole.GOAL_PLAN),
          GoalStep(
            name: '青禾',
            memberId: 'remote/c',
            role: GoalRole.GOAL_CONTRIBUTE,
          ),
        ],
      );
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GoalProgress(state: state, compact: false)),
      ),
    );
    expect(find.textContaining('小芽 · 平板 · 规划'), findsOneWidget);
    await tester.tap(find.text('查看分工'));
    await tester.pumpAndSettle();
    expect(find.text('原目标'), findsOneWidget);
    expect(find.textContaining('小芽 · 平板'), findsWidgets);

    state.updateGoal(
      ChatGoal(
        id: 'goal-one',
        objective: '原目标',
        state: GoalState.GOAL_ACTIVE,
        current: 1,
        steps: [
          GoalStep(
            name: '小芽',
            memberId: 'remote/b',
            role: GoalRole.GOAL_PLAN,
            resultSeq: 1,
          ),
          GoalStep(
            name: '青禾',
            memberId: 'remote/c',
            role: GoalRole.GOAL_CONTRIBUTE,
            assignment: '核对资料',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('青禾 · 笔记本'), findsOneWidget);
    expect(find.textContaining('协作 · 进行中'), findsOneWidget);
    expect(find.textContaining('核对资料'), findsOneWidget);

    state.selected = 'group/other';
    state.updateGoal(
      ChatGoal(
        id: 'goal-two',
        objective: '另一个目标，不应串入',
        state: GoalState.GOAL_ACTIVE,
        steps: [GoalStep(name: '另一位成员')],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('当前会话已切换，此协作目标不再显示。'), findsOneWidget);
    expect(find.text('另一个目标，不应串入'), findsNothing);
    expect(find.text('原目标'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('完成状态使用不重复的摘要', (tester) async {
    final state = _State()
      ..selected = 'group/g'
      ..activeGoal = ChatGoal(
        id: 'done',
        objective: '完成目标',
        state: GoalState.GOAL_SUCCEEDED,
        current: 1,
        steps: [GoalStep(name: '阿墨', memberId: 'a')],
      );
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GoalProgress(state: state, compact: true)),
      ),
    );
    expect(find.textContaining('协作完成 · 1/1'), findsOneWidget);
    expect(find.textContaining('已完成 · 1/1 · 已完成'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
