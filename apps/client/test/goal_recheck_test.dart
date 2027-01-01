import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/workspace/controller.dart';
import 'package:onagents/workspace/goal_result.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';

class _Transport implements LocalTransport {
  @override
  Future<void> start() async {}
  @override
  Future<Reply> request(Command command) =>
      throw StateError('核查不应直接调用验收、改稿或读取资料');
}

class _Workspace extends WorkspaceController {
  _Workspace()
    : super(
        LocalSession(_Transport()),
        const GitHubAccount('user', 'User', 'user'),
      ) {
    selected = 'group/a';
    book = ConversationView(
      thread: selected,
      groups: [
        ChatGroup(id: 'a', revision: 3, agentIds: ['one', 'two'], lead: 'one'),
      ],
      goal: ChatGoal(
        id: 'source-42',
        groupRevision: 3,
        state: GoalState.GOAL_SUCCEEDED,
        objective: '旧目标不应自动外发',
        allowConsult: true,
        editions: [
          GoalEdition(resultSeq: 1, body: '旧版'),
          GoalEdition(resultSeq: 2, body: '周一上线。未选择的资料摘要。'),
        ],
      ),
      supportsGoalControls: true,
    );
  }

  @override
  bool get canPostGroup => true;
  @override
  bool get ready => true;
  @override
  bool get canStartGoal => true;
  @override
  bool get canPrepareGoal => true;
  String? started;

  @override
  Future<bool> startGoal(
    String objective, {
    bool allowConsult = false,
    InferenceRunLimits? limits,
  }) async {
    expect(allowConsult, isFalse);
    expect(limits, isNull);
    started = objective;
    return true;
  }

  void switchGroup() {
    selected = 'group/b';
    notifyListeners();
  }

  void changeMembers() {
    book.groups.single.revision++;
    notifyListeners();
  }
}

Future<void> _tap(WidgetTester t, Finder target) async {
  await t.ensureVisible(target);
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<_Workspace> _open(WidgetTester t) async {
  final state = _Workspace();
  addTearDown(state.dispose);
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showGoalResult(context, state, state.goal!),
            child: const Text('成果'),
          ),
        ),
      ),
    ),
  );
  await _tap(t, find.text('成果'));
  return state;
}

void main() {
  testWidgets('核查只带用户提供的疑点和来源版本，明确提交才启动新目标', (t) async {
    t.view.physicalSize = const Size(360, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final state = await _open(t);
    await _tap(t, find.text('第 1 版'));
    expect(find.text('重新核查'), findsNothing);
    await _tap(t, find.text('第 2 版'));
    await _tap(t, find.text('重新核查'));
    final next = find.widgetWithText(FilledButton, '编辑核查目标');
    expect(t.widget<FilledButton>(next).onPressed, isNull);
    const issue = '原稿说周一上线，是否应为周二？';
    await t.enterText(find.byKey(const ValueKey('recheck-request')), issue);
    await t.pumpAndSettle();
    await _tap(t, next);
    expect(state.started, isNull);
    for (final key in ['goal-consult', 'goal-recall', 'goal-ask-local']) {
      expect(
        t.widget<CheckboxListTile>(find.byKey(ValueKey(key))).value,
        isFalse,
      );
    }
    await _tap(t, find.byKey(const ValueKey('start-goal')));
    final objective = state.started!;
    expect(objective, startsWith('【重新核查 source-42 第 2 版】\n'));
    for (final part in [issue, '重新获得授权', '原依据', '新依据', '差异', '待核实']) {
      expect(objective, contains(part));
    }
    expect(objective, isNot(contains('未选择的资料摘要')));
    expect(objective, isNot(contains('旧目标不应自动外发')));
    expect(objective.runes.length, lessThanOrEqualTo(600));
    expect(state.goal!.accepted, isFalse);
    expect(find.text('协作成果'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('成果面板打开后群成员变化，不能从旧版继续核查', (t) async {
    final state = await _open(t);
    await _tap(t, find.text('重新核查'));
    state.changeMembers();
    await t.pumpAndSettle();
    expect(find.text('编辑核查目标'), findsNothing);
    expect(find.textContaining('请关闭后查看最新版本'), findsOneWidget);
    expect(state.started, isNull);
  });

  testWidgets('切换会话后不允许对原群发起核查', (t) async {
    final state = await _open(t);
    await _tap(t, find.text('重新核查'));
    state.switchGroup();
    await t.pumpAndSettle();
    expect(find.text('编辑核查目标'), findsNothing);
    expect(find.textContaining('当前任务已切换'), findsOneWidget);
    expect(state.started, isNull);
  });
}
