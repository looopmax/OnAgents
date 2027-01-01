import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/workspace/controller.dart';
import 'package:onagents/workspace/goal_panel.dart';
import 'package:onagents/workspace/goal_result.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';

import 'local_test.dart' show MemoryLink, fixture;

class _Templates extends Fake implements PersonalTemplateStore {
  final items = <PersonalTemplate>[];
  @override
  Future<List<PersonalTemplate>> load() async => [...items];
  @override
  Future<bool> add(PersonalTemplate item) async {
    if (items.any((existing) => existing.name == item.name)) return false;
    items.add(item);
    return true;
  }

  @override
  Future<bool> remove(PersonalTemplate item) async => items.remove(item);
}

class _Workspace extends WorkspaceController {
  _Workspace()
    : super(
        LocalSession(MemoryLink(fixture(null))),
        const GitHubAccount('u', 'User', 'u'),
      ) {
    selected = 'group/g';
    book = ConversationView(
      thread: selected,
      supportsGoalControls: true,
      groups: [
        ChatGroup(id: 'g', revision: 1, lead: 'a', agentIds: ['a', 'b']),
      ],
      agents: [ChatAgent(id: 'a', revision: 1)],
      goal: ChatGoal(
        id: 'accepted',
        groupRevision: 1,
        state: GoalState.GOAL_SUCCEEDED,
        objective: '【重新核查 source-id 第 1 版】\n核对报告',
        allowConsult: true,
        editions: [GoalEdition(body: '保密成果', request: '不保存的修订要求')],
      ),
    );
  }
  final fake = _Templates();
  @override
  _Templates get personalTemplates => fake;
  @override
  bool get canStartGoal => true;
  @override
  bool get canPostGoal => true;
  (String, bool)? sent;
  @override
  Future<bool> startGoal(
    String objective, {
    bool allowConsult = false,
    InferenceRunLimits? limits,
  }) async {
    sent = (objective, allowConsult);
    return true;
  }
}

void main() {
  testWidgets('验收后保存并跨群和私聊复用，取消覆盖保留草稿，删除要确认', (t) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final state = _Workspace();
    addTearDown(() {
      state.dispose();
      state.session.dispose();
    });
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                TextButton(
                  onPressed: () => showGoalResult(context, state, state.goal!),
                  child: const Text('成果'),
                ),
                TextButton(
                  onPressed: () =>
                      editGoal(context, state, initialObjective: '未提交草稿'),
                  child: const Text('新任务'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    Future<void> click(String label) => tap(find.text(label));
    await click('成果');
    expect(find.text('保存为个人模板'), findsNothing);
    await tap(find.byTooltip('关闭'));
    state.book.goal.accepted = true;
    await click('成果');
    await click('保存为个人模板');
    final fields = find.byType(TextField);
    expect(t.widget<TextField>(fields.last).controller!.text, '核对报告');
    await t.enterText(fields.first, '报告复核');
    await t.enterText(fields.last, '核对本周数据');
    await click('保存模板');
    expect(state.personalTemplates.items.single, (
      name: '报告复核',
      objective: '核对本周数据',
      consult: true,
    ));
    await click('保存为个人模板');
    await t.enterText(fields.first, '报告复核');
    await click('保存模板');
    expect(find.textContaining('已有同名模板'), findsOneWidget);
    await tap(find.byTooltip('关闭').last);
    await tap(find.byTooltip('关闭'));
    await click('新任务');
    await click('个人模板');
    await click('报告复核');
    await tap(find.byTooltip('关闭').last);
    final objective = find.byKey(const ValueKey('goal-objective'));
    expect(t.widget<TextField>(objective).controller!.text, '未提交草稿');
    await click('个人模板');
    await click('报告复核');
    await click('替换目标');
    expect(state.sent, isNull);
    expect(t.widget<TextField>(objective).controller!.text, '核对本周数据');
    await tap(find.byKey(const ValueKey('start-goal')));
    expect(state.sent, ('核对本周数据', true));
    state.selected = state.book.thread = 'agent/a';
    state.book.clearGoal();
    await click('新任务');
    await click('个人模板');
    await click('报告复核');
    await click('替换目标');
    await t.enterText(objective, '新任务内容');
    await tap(find.byKey(const ValueKey('start-goal')));
    expect(state.sent, ('新任务内容', false));
    await click('新任务');
    await click('个人模板');
    await tap(find.byTooltip('删除模板'));
    await click('确认删除');
    expect(find.textContaining('本机还没有个人模板'), findsOneWidget);
    expect(state.personalTemplates.items, isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
