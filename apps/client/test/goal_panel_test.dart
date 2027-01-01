import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_chat/onagents_chat.dart';
import 'package:onagents/workspace/controller.dart';
import 'package:onagents/workspace/goal_panel.dart';
import 'package:onagents/workspace/goal_source.dart';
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
  GoalReview? activeReview;
  bool allowStart = true;
  bool allowPrepare = false;
  bool localModelAvailable = false;
  bool allowStop = true;
  String? started;
  bool requestedConsult = false;
  GoalAdjustment? adjusted;
  @override
  bool get ready => true;
  @override
  Future<bool> adjustGoal(
    String thread,
    String id,
    GoalAdjustment change,
  ) async {
    if (goal?.generation != change.generation ||
        goal?.id != id ||
        thread != selected) {
      return false;
    }
    adjusted = change;
    return true;
  }

  GoalOptions? preparedOptions;
  String? preparedObjective;
  UiEvent? approvedAnswer;
  bool? approvedFiles;
  bool? approvedSkipQuestions;
  String? discarded;
  (int, String?)? decision;
  @override
  bool get canPostGroup => true;
  @override
  bool canDecideGoal(String thread, String id, int version) =>
      thread == selected &&
      id == activeGoal?.id &&
      version == activeGoal?.editions.length;
  @override
  Future<bool> decideGoal(
    String thread,
    String id,
    int version, {
    String? request,
  }) async {
    if (!canDecideGoal(thread, id, version)) return false;
    decision = (version, request);
    return true;
  }

  void updateGoal(ChatGoal goal) {
    activeGoal = goal;
    notifyListeners();
  }

  @override
  ChatGroup? get group => selectedGroup;
  @override
  ChatGoal? get goal => activeGoal;
  @override
  GoalReview? get review => activeReview;
  @override
  bool get canStartGoal => allowStart;
  @override
  bool get canPrepareGoal => allowPrepare;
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
  Future<bool> startGoal(
    String objective, {
    bool allowConsult = false,
    InferenceRunLimits? limits,
  }) async {
    started = objective;
    requestedConsult = allowConsult;
    return true;
  }

  @override
  Future<bool> prepareGoal(
    String objective,
    GoalOptions options, {
    InferenceRunLimits? limits,
    bool allowConsult = false,
  }) async {
    preparedObjective = objective;
    preparedOptions = options;
    return true;
  }

  @override
  bool modelReady(ChatBackend? backend) => localModelAvailable;

  @override
  Future<bool> approveGoal(
    String reviewId, {
    UiEvent? answer,
    required bool allowFiles,
    bool skipQuestions = false,
  }) async {
    approvedAnswer = answer;
    approvedFiles = allowFiles;
    approvedSkipQuestions = skipQuestions;
    return true;
  }

  @override
  Future<bool> discardGoal(String reviewId) async {
    discarded = reviewId;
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
  Future<void> openEditor(
    WidgetTester t,
    _State state, {
    String text = '',
    GoalSource? recheck,
  }) async {
    addTearDown(state.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => editGoal(
                context,
                state,
                initialObjective: text,
                recheck: recheck,
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('打开'));
    await t.pumpAndSettle();
  }

  final input = find.byKey(const ValueKey('goal-objective'));
  final start = find.byKey(const ValueKey('start-goal'));

  testWidgets('新目标从空白开始，只提交用户填写的内容', (t) async {
    final state = _State()..allowPrepare = true;
    await openEditor(t, state);
    for (final name in ['方案评审', '项目周报', '资料调研']) {
      expect(find.text(name), findsNothing);
    }
    expect(t.widget<TextField>(input).controller!.text, isEmpty);
    expect(state.started, isNull);
    expect(state.preparedObjective, isNull);
    await t.enterText(input, '仅核对日期');
    await t.pumpAndSettle();
    await t.ensureVisible(start);
    await t.pumpAndSettle();
    await t.tap(start);
    await t.pumpAndSettle();
    expect(state.started, '仅核对日期');
    expect(state.preparedOptions, isNull);
  });

  testWidgets('超长草稿不截断，精简后才允许提交', (t) async {
    final text = '好' * 601;
    await openEditor(t, _State(), text: text);
    expect(t.widget<TextField>(input).controller!.text, text);
    expect(t.widget<FilledButton>(start).onPressed, isNull);
    expect(find.textContaining('目标超过'), findsOneWidget);
    await t.enterText(input, '精简目标');
    await t.pump();
    expect(t.widget<FilledButton>(start).onPressed, isNotNull);
  });

  testWidgets('成员变化后旧编辑器不向新成员提交', (t) async {
    final state = _State();
    await openEditor(t, state, text: '未发送的草稿');
    final submit = t.widget<FilledButton>(start).onPressed!;
    state.selectedGroup!.revision++;
    submit();
    state.updateGoal(ChatGoal(id: 'next'));
    await t.pumpAndSettle();
    expect(state.started, isNull);
    expect(find.textContaining('请关闭后重新核对'), findsOneWidget);
    expect(start, findsNothing);
  });

  testWidgets('核查不继承旧材料，旧版本变化时阻止提交', (t) async {
    final state = _State()
      ..allowPrepare = true
      ..activeGoal = ChatGoal(id: 'original', generation: 1);
    await openEditor(
      t,
      state,
      text: '核对日期',
      recheck: const GoalSource('original', 1),
    );
    expect(find.textContaining('原文件授权不会沿用'), findsOneWidget);
    expect(find.textContaining('未选择新文件'), findsOneWidget);
    expect(
      t
          .widget<CheckboxListTile>(find.byKey(const ValueKey('goal-recall')))
          .value,
      isFalse,
    );
    state.updateGoal(ChatGoal(id: 'original', generation: 2));
    await t.pumpAndSettle();
    expect(start, findsNothing);
    expect(state.preparedOptions, isNull);
  });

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
    expect(find.textContaining('分工预计调用：4 次'), findsOneWidget);
    expect(find.textContaining('平板'), findsWidgets);
    expect(find.textContaining('不会授予工具权限'), findsOneWidget);
    expect(find.byKey(const ValueKey('goal-recall')), findsNothing);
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

  testWidgets('准备选项默认关闭，未选择时继续基础开始流程', (tester) async {
    final state = _State()..allowPrepare = true;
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
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey('goal-ask-local')),
          )
          .value,
      isFalse,
    );
    expect(
      tester
          .widget<CheckboxListTile>(find.byKey(const ValueKey('goal-recall')))
          .value,
      isFalse,
    );
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey('goal-ask-local')),
          )
          .onChanged,
      isNull,
      reason: '没有本机成员和模型时不能启用提问',
    );
    await tester.enterText(
      find.byKey(const ValueKey('goal-objective')),
      '直接整理进展',
    );
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('start-goal')));
    await tester.tap(find.byKey(const ValueKey('start-goal')));
    await tester.pumpAndSettle();
    expect(state.started, '直接整理进展');
    expect(state.preparedObjective, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('勾选可选准备后只创建审核，不直接开始协作', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = _State()..allowPrepare = true;
    state
      ..localModelAvailable = true
      ..book.agents.add(state.roster.first);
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
    await tester.enterText(
      find.byKey(const ValueKey('goal-objective')),
      '整理近期成果',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('goal-recall')));
    await tester.tap(find.byKey(const ValueKey('goal-ask-local')));
    await tester.pump();
    expect(find.textContaining('分工预计调用：5 次'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('goal-recall')));
    await tester.tap(find.byKey(const ValueKey('goal-recall')));
    await tester.pump();
    await tester.ensureVisible(find.text('准备并审核'));
    expect(find.text('准备并审核'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('start-goal')));
    await tester.tap(find.byKey(const ValueKey('start-goal')));
    await tester.pumpAndSettle();
    expect(state.preparedObjective, '整理近期成果');
    expect(state.preparedOptions?.recall, isTrue);
    expect(state.preparedOptions?.ask, isTrue);
    expect(state.started, isNull);
  });

  testWidgets('定向求助需要主动选择，预算会包含额外的两次调用', (t) async {
    final state = _State();
    state.book.supportsGoalControls = true;
    addTearDown(state.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => editGoal(context, state),
              child: const Text('新目标'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('新目标'));
    await t.pumpAndSettle();
    final allow = find.byKey(const ValueKey('goal-consult'));
    expect(t.widget<CheckboxListTile>(allow).value, isFalse);
    await t.ensureVisible(allow);
    await t.tap(allow);
    await t.pumpAndSettle();
    expect(find.textContaining('分工预计调用：6 次'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('goal-objective')), '一起规划');
    await t.pumpAndSettle();
    final button = find.byKey(const ValueKey('start-goal'));
    await t.ensureVisible(button);
    await t.tap(button);
    await t.pumpAndSettle();
    expect(state.requestedConsult, isTrue);
  });

  testWidgets('并行显示多台执行设备，暂停后修改分工需要重新确认费用', (t) async {
    t.view.physicalSize = const Size(390, 790);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final initial = ChatGoal(
      id: 'run',
      generation: 3,
      current: 1,
      state: GoalState.GOAL_ACTIVE,
      objective: '整合路线',
      steps: [
        GoalStep(memberId: 'remote/b', name: '小芽', resultSeq: 7),
        GoalStep(
          memberId: 'a',
          name: '阿墨',
          role: GoalRole.GOAL_CONTRIBUTE,
          pendingSeq: 8,
          attempts: 2,
          dispatches: [
            GoalDispatch(
              memberId: 'remote/b',
              name: '小芽',
              sequence: 5,
              started: 120,
              deadline: 420,
              finished: 420,
              state: DispatchState.DISPATCH_TIMEOUT,
            ),
            GoalDispatch(
              memberId: 'a',
              name: '阿墨',
              sequence: 8,
              started: 450,
              deadline: 950,
              state: DispatchState.DISPATCH_WAITING,
            ),
          ],
          assignment: '核验',
          contract: GoalStepContract(completion: '列出来源'),
          requires: [0],
        ),
        GoalStep(
          memberId: 'remote/c',
          name: '青禾',
          role: GoalRole.GOAL_CONTRIBUTE,
          pendingSeq: 9,
          assignment: '补充',
          requires: [0],
        ),
        GoalStep(
          memberId: 'remote/b',
          name: '小芽',
          role: GoalRole.GOAL_SYNTHESIZE,
        ),
      ],
    );
    final state = _State()
      ..selected = 'group/g'
      ..activeGoal = initial;
    state.book.supportsGoalControls = true;
    addTearDown(state.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: state,
            builder: (context, _) => GoalProgress(state: state, compact: true),
          ),
        ),
      ),
    );
    Future<void> tap(Finder finder) async {
      await t.ensureVisible(finder);
      await t.tap(finder);
      await t.pumpAndSettle();
    }

    expect(find.text('2 项并行中 · 1/4'), findsOneWidget);
    await tap(find.text('分工'));
    expect(find.text('协作 · 进行中'), findsNWidgets(2));
    expect(find.text('完成条件：列出来源'), findsOneWidget);
    await tap(find.text('执行记录 · 2'));
    expect(find.textContaining('等待超时'), findsOneWidget);
    expect(find.textContaining('等待答复'), findsOneWidget);
    expect(find.textContaining('实际用量'), findsOneWidget);
    await tap(find.text('执行记录 · 2'));
    await tap(find.text('暂停协作'));
    await tap(find.text('确认暂停'));
    expect(state.adjusted!.resume, isFalse);
    final paused = initial.deepCopy()
      ..generation = 4
      ..paused = true;
    for (final s in paused.steps) {
      s.pendingSeq = 0;
    }
    state.updateGoal(paused);
    await t.pumpAndSettle();
    await tap(find.text('分工'));
    await tap(find.text('调整并继续'));
    final submit = find.byKey(const ValueKey('goal-adjust-submit'));
    expect(t.widget<FilledButton>(submit).onPressed, isNull);
    await tap(find.byKey(const ValueKey('goal-change-step')));
    await tap(find.text('第 2 步 · 阿墨').last);
    await tap(find.byKey(const ValueKey('goal-change-member-2')));
    await tap(find.text('小芽 · 平板').last);
    final fee = find.byKey(const ValueKey('goal-confirm-cost'));
    await tap(fee);
    expect(t.widget<FilledButton>(submit).onPressed, isNotNull);
    await t.enterText(
      find.byKey(const ValueKey('goal-change-instruction')),
      '核验日期',
    );
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(submit).onPressed, isNull);
    await tap(find.byKey(const ValueKey('goal-inputs-2')));
    await tap(find.text('仅目标与前置产物').last);
    final condition = find.byKey(const ValueKey('goal-change-completion'));
    await t.ensureVisible(condition);
    await t.enterText(condition, '列出日期及其来源');
    await t.pumpAndSettle();
    final edits = find.textContaining('目标：核验 → 核验日期');
    expect(edits, findsOneWidget);
    final diff = t.widget<Text>(edits).data!;
    expect(diff, contains('完成条件：列出来源 → 列出日期及其来源'));
    expect(diff, contains('输入范围：'));
    expect(diff, contains('负责人：'));
    expect(find.textContaining('第 1 步 · 小芽\n保留已交付成果'), findsOneWidget);
    expect(find.textContaining('第 3 步 · 青禾\n按原分工继续'), findsOneWidget);
    expect(find.textContaining('第 4 步 · 小芽\n使用调整后的前置产物再执行'), findsOneWidget);
    expect(state.adjusted!.resume, isFalse);
    expect(t.widget<FilledButton>(submit).onPressed, isNull);
    await tap(fee);
    await tap(submit);
    expect(state.adjusted!.assignment, '核验日期');
    expect(state.adjusted!.contract.dependenciesOnly, isTrue);
    expect(state.adjusted!.contract.completion, '列出日期及其来源');
    expect(state.adjusted!.target, 'remote/b');
    expect(state.adjusted!.step, 2);
    expect(state.adjusted!.confirmCost, isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets('单成员目标显示交付进度，不展示分工或汇总阶段', (tester) async {
    final state = _State()
      ..selected = 'group/g'
      ..selectedGroup = ChatGroup(id: 'g', agentIds: ['a'], lead: 'a')
      ..activeGoal = ChatGoal(
        id: 'direct',
        objective: '核对资料',
        state: GoalState.GOAL_ACTIVE,
        steps: [
          GoalStep(
            memberId: 'a',
            name: '阿墨',
            role: GoalRole.GOAL_SYNTHESIZE,
            pendingSeq: 1,
          ),
        ],
      );
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GoalProgress(state: state, compact: true)),
      ),
    );
    await tester.tap(find.text('进度'));
    await tester.pumpAndSettle();
    expect(find.text('执行进度'), findsOneWidget);
    expect(find.textContaining('直接交付'), findsWidgets);
    expect(find.textContaining('汇总'), findsNothing);
    expect(find.textContaining('旧计划'), findsNothing);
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

  testWidgets('在窄屏查看三版成果，比较非相邻版本并提交修改', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = _State()
      ..allowStop = false
      ..selected = 'group/g'
      ..activeGoal = ChatGoal(
        id: 'result',
        state: GoalState.GOAL_SUCCEEDED,
        objective: '发布安排',
        editions: [
          GoalEdition(body: '周一'),
          GoalEdition(body: '周二', request: '修改日期'),
          GoalEdition(body: '周三', request: '再次修改日期'),
        ],
      );
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GoalProgress(state: state, compact: true)),
      ),
    );
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text('成果'));
    await tap(find.text('第 1 版'));
    expect(find.textContaining('这是历史版本'), findsOneWidget);
    expect(find.text('修改成果'), findsNothing);
    await tap(find.text('第 3 版'));
    await tap(find.byTooltip('选择对比版本'));
    await tap(find.text('与第 1 版对比'));
    expect(find.text('v1'), findsOneWidget);
    expect(find.text('v3'), findsOneWidget);
    await tap(find.byTooltip('关闭').last);
    await tap(find.text('修改成果'));
    await tester.enterText(
      find.byKey(const ValueKey('revision-request')),
      '补上时间',
    );
    await tester.pumpAndSettle();
    await tap(find.text('提交修改'));
    expect(state.decision, (3, '补上时间'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('审阅时出现新版本不允许误验收', (tester) async {
    final state = _State()
      ..allowStop = false
      ..selected = 'group/g'
      ..activeGoal = ChatGoal(
        id: 'result',
        state: GoalState.GOAL_SUCCEEDED,
        editions: [GoalEdition(body: '第一版')],
      );
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GoalProgress(state: state, compact: false)),
      ),
    );
    await tester.tap(find.text('查看成果'));
    await tester.pumpAndSettle();
    expect(find.text('验收第 1 版'), findsOneWidget);
    state.updateGoal(
      state.goal!.deepCopy()..editions.add(GoalEdition(body: '第二版')),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('请关闭后查看最新版本'), findsOneWidget);
    expect(find.text('验收第 1 版'), findsNothing);
    expect(state.decision, isNull);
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

  testWidgets('审核首项和末项与实际提交的协议序号一致', (tester) async {
    final state = _State()
      ..allowPrepare = true
      ..activeReview = GoalReview(
        id: 'choices',
        objective: '天文馆观星夜',
        expires: DateTime.now().millisecondsSinceEpoch ~/ 1000 + 600,
        surface: UiSurface(
          version: 1,
          id: 'audience',
          fields: [
            UiField(
              id: 1,
              kind: UiKind.SINGLE,
              label: '邀请对象',
              options: ['公众', '专业爱好者'],
            ),
            UiField(
              id: 2,
              kind: UiKind.MULTIPLE,
              label: '要求',
              options: ['简明', '专业', '亲切'],
            ),
          ],
          actions: ['确认偏好'],
        ),
      );
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GoalProgress(state: state, compact: true)),
      ),
    );
    await tester.tap(find.text('审核'));
    await tester.pumpAndSettle();
    for (final control in [
      find.byKey(const ValueKey('agent-choice-1-1')),
      find.byKey(const ValueKey('agent-choice-2-3')),
      find.byKey(const ValueKey('agent-choice-2-1')),
      find.text('确认偏好'),
    ]) {
      await tester.ensureVisible(control);
      await tester.tap(control);
      await tester.pumpAndSettle();
    }
    expect(find.text('邀请对象：公众'), findsOneWidget);
    expect(find.text('要求：简明、亲切'), findsOneWidget);
    expect(find.text('所选操作：确认偏好'), findsOneWidget);
    expect(state.approvedAnswer, isNull);
    await tester.tap(find.byKey(const ValueKey('approve-goal-review')));
    await tester.pumpAndSettle();
    expect(state.approvedAnswer!.answers.first.selection.indices, [1]);
    expect(state.approvedAnswer!.answers.last.selection.indices, [1, 3]);
  });

  testWidgets('表单回复先留本机，文件只由独立确认按钮一次授权', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = _State()
      ..allowPrepare = true
      ..selectedGroup = ChatGroup(
        id: 'g',
        revision: 3,
        name: '星空展组',
        agentIds: ['a', 'remote/b'],
        lead: 'a',
      )
      ..activeReview = GoalReview(
        id: 'review-1',
        objective: '设计开场活动',
        groupRevision: 3,
        expires: DateTime.now().millisecondsSinceEpoch ~/ 1000 + 600,
        sources: [Source(path: '/home/user/brief.md', bytes: 900)],
        recall: true,
        memory: '过去的活动反馈摘要。',
        designer: 'a',
        surface: UiSurface(
          version: 1,
          id: 'question-1',
          fields: [
            UiField(id: 1, kind: UiKind.TEXT, label: '补充关键要求', required: true),
          ],
          actions: ['提交回复'],
        ),
      );
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GoalProgress(state: state, compact: true)),
      ),
    );
    expect(find.byKey(const ValueKey('goal-review-progress')), findsOneWidget);
    await tester.tap(find.text('审核'));
    await tester.pumpAndSettle();
    expect(find.textContaining('/home/user/brief.md · 900 字节'), findsOneWidget);
    expect(find.text('过去的活动反馈摘要。'), findsOneWidget);
    expect(find.textContaining('可能在回复中复述'), findsOneWidget);
    expect(find.textContaining('可能包含云端模型'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), '不使用明火');
    await tester.ensureVisible(find.text('提交回复'));
    await tester.tap(find.text('提交回复'));
    await tester.pumpAndSettle();
    expect(state.approvedAnswer, isNull, reason: 'AgentSurface 只提交到本机审核页');
    expect(state.approvedFiles, isNull);
    expect(find.textContaining('已记录回答'), findsOneWidget);
    expect(find.textContaining('本机待核对回复'), findsOneWidget);
    expect(find.textContaining('不使用明火'), findsWidgets);
    await tester.tap(find.text('修改回答'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '不使用明火或烟雾');
    await tester.ensureVisible(find.text('提交回复'));
    await tester.tap(find.text('提交回复'));
    await tester.pumpAndSettle();
    expect(find.textContaining('不使用明火或烟雾'), findsWidgets);

    await tester.ensureVisible(
      find.byKey(const ValueKey('allow-reviewed-files-once')),
    );
    await tester.tap(find.byKey(const ValueKey('allow-reviewed-files-once')));
    await tester.pump();
    await tester.ensureVisible(
      find.byKey(const ValueKey('approve-goal-review')),
    );
    await tester.tap(find.byKey(const ValueKey('approve-goal-review')));
    await tester.pumpAndSettle();
    expect(state.approvedAnswer, isNotNull);
    expect(state.approvedAnswer!.answers.single.text, '不使用明火或烟雾');
    expect(state.approvedFiles, isTrue);
    expect(state.approvedSkipQuestions, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('过期审核禁止开始但允许明确丢弃', (tester) async {
    final state = _State()
      ..activeReview = GoalReview(
        id: 'expired',
        objective: '过期目标',
        groupRevision: 0,
        expires: DateTime.now().millisecondsSinceEpoch ~/ 1000 - 3,
      );
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GoalProgress(state: state, compact: false)),
      ),
    );
    await tester.tap(find.text('查看审核'));
    await tester.pumpAndSettle();
    expect(find.text('审核已过期，请丢弃后重新准备。'), findsOneWidget);
    final approve = tester.widget<FilledButton>(
      find.byKey(const ValueKey('approve-goal-review')),
    );
    expect(approve.onPressed, isNull);
    await tester.tap(find.text('返回群聊'));
    await tester.pumpAndSettle();
    expect(state.discarded, isNull, reason: '返回群聊不会丢弃审核');
    await tester.tap(find.text('查看审核'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('丢弃审核'));
    await tester.pumpAndSettle();
    expect(state.discarded, 'expired');
    expect(tester.takeException(), isNull);
  });

  testWidgets('可跳过提问并恢复，跳过时不会提交回答', (tester) async {
    final state = _State()
      ..activeReview = GoalReview(
        id: 'ask-review',
        objective: '整理活动方案',
        groupRevision: 0,
        expires: DateTime.now().millisecondsSinceEpoch ~/ 1000 + 600,
        surface: UiSurface(
          version: 1,
          id: 'ask-surface',
          fields: [UiField(id: 1, kind: UiKind.TEXT, label: '问题')],
          actions: ['提交回复'],
        ),
      );
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GoalProgress(state: state, compact: true)),
      ),
    );
    await tester.tap(find.text('审核'));
    await tester.pumpAndSettle();
    expect(find.byType(AgentSurface), findsOneWidget);
    await tester.ensureVisible(find.text('跳过提问，沿用原目标'));
    await tester.tap(find.text('跳过提问，沿用原目标'));
    await tester.pumpAndSettle();
    expect(find.byType(AgentSurface), findsNothing);
    expect(find.textContaining('这次回答内容不会提供给成员'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('approve-goal-review')),
          )
          .onPressed,
      isNotNull,
    );
    await tester.ensureVisible(find.text('恢复提问'));
    await tester.tap(find.text('恢复提问'));
    await tester.pumpAndSettle();
    expect(find.byType(AgentSurface), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('approve-goal-review')),
          )
          .onPressed,
      isNull,
    );
    await tester.ensureVisible(find.text('跳过提问，沿用原目标'));
    await tester.tap(find.text('跳过提问，沿用原目标'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('approve-goal-review')));
    await tester.pumpAndSettle();
    expect(state.approvedAnswer, isNull);
    expect(state.approvedSkipQuestions, isTrue);
    expect(state.approvedFiles, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('群组版本变化后禁止批准并保留丢弃入口', (tester) async {
    final state = _State()
      ..selectedGroup = ChatGroup(
        id: 'g',
        revision: 2,
        name: '协作组',
        agentIds: ['a'],
      )
      ..activeReview = GoalReview(
        id: 'stale-review',
        objective: '旧版本目标',
        groupRevision: 2,
        expires: DateTime.now().millisecondsSinceEpoch ~/ 1000 + 600,
      );
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GoalProgress(state: state, compact: false)),
      ),
    );
    await tester.tap(find.text('查看审核'));
    await tester.pumpAndSettle();
    state.selectedGroup = state.selectedGroup!.deepCopy()..revision = 3;
    state.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('群组版本已变化，请丢弃旧审核后重新准备。'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('approve-goal-review')),
          )
          .onPressed,
      isNull,
    );
    expect(find.text('丢弃审核'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('切换会话后审核页隐藏新目标且清空本地回答状态', (tester) async {
    final state = _State()
      ..activeReview = GoalReview(
        id: 'review-old',
        objective: '旧目标',
        groupRevision: 0,
        expires: DateTime.now().millisecondsSinceEpoch ~/ 1000 + 600,
        surface: UiSurface(
          version: 1,
          id: 'old-surface',
          fields: [UiField(id: 1, kind: UiKind.TEXT, label: '问题')],
          actions: ['提交回复'],
        ),
      );
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GoalProgress(state: state, compact: false)),
      ),
    );
    await tester.tap(find.text('查看审核'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('跳过提问，沿用原目标'));
    await tester.tap(find.text('跳过提问，沿用原目标'));
    await tester.pumpAndSettle();
    expect(find.textContaining('这次回答内容不会提供给成员'), findsOneWidget);

    state.selected = 'group/other';
    state.activeReview = GoalReview(
      id: 'review-new',
      objective: '新会话的目标不可串入',
      groupRevision: 0,
      expires: DateTime.now().millisecondsSinceEpoch ~/ 1000 + 600,
    );
    state.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('当前会话或账号已变化，请关闭此审核页。'), findsOneWidget);
    expect(find.text('新会话的目标不可串入'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
