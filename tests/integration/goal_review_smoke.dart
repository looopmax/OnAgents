import 'dart:async';
import 'dart:io';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'smoke_support.dart';

Future<T> _until<T>(String label, Future<T?> Function() attempt) async {
  final end = DateTime.now().add(const Duration(seconds: 80));
  do {
    final value = await attempt();
    if (value != null) return value;
    await Future<void>.delayed(const Duration(milliseconds: 300));
  } while (DateTime.now().isBefore(end));
  throw TimeoutException('Waiting for $label');
}

UiEvent _answer(
  GoalReview review, {
  required int action,
  int choice = 1,
  String? surfaceId,
}) => UiEvent(
  version: 1,
  surfaceId: surfaceId ?? review.surface.id,
  action: action,
  answers: [
    UiAnswer(fieldId: 1, selection: UiSelection(indices: [choice])),
  ],
);

Future<void> exerciseGoalReview(
  ConversationClient a,
  ConversationClient b,
  AccountAgent atB,
  Future<dynamic> Function(Map<String, dynamic>) control,
) async {
  const thread = 'group/evidence';
  const fileSecret = 'EVIDENCE_ONLY_APPROVED_EXCERPT_731';
  const oldFile = 'EVIDENCE_VERSION_BEFORE_REPLACEMENT';
  const hiddenChoice = '详细要点';
  const chosenChoice = '简短摘要';
  const objective = '根据会议纪要准备一份可核对的简短说明';
  await a.request(
    ConversationCommand(
      action: ConversationAction.SAVE_GROUP,
      thread: thread,
      group: ChatGroup(
        id: 'evidence',
        name: '证据核对',
        agentIds: ['writer', 'remote/${atB.id}'],
        lead: 'writer',
      ),
    ),
  );
  await _until<ConversationView>('B receives the evidence group', () async {
    if (!(await b.read('')).groups.any((g) => g.id == 'evidence')) return null;
    final view = await b.read(thread);
    return view.groups.any((g) => g.id == 'evidence') ? view : null;
  });

  final fixturePath =
      await control({
            'action': 'create-review-file',
            'contents': '$oldFile\n这份内容仅在文件授权后可进入模型上下文。',
          })
          as String;
  // Darwin temp roots can be returned through /var -> /private/var. The
  // Host's file selector rejects symlinked path components by design.
  final path = await File(fixturePath).resolveSymbolicLinks();
  final countBeforePrepare =
      await control({'action': 'inferences', 'host': 'A'}) as int;
  late final ConversationView prepared;
  try {
    prepared = await a.request(
      ConversationCommand(
        action: ConversationAction.PREPARE_GOAL,
        thread: thread,
        text: objective,
        goalOptions: GoalOptions(ask: true, paths: [path]),
      ),
    );
  } on ChatFailure catch (error) {
    throw StateError('PREPARE_GOAL failed: ${error.message}');
  }
  final review = await _until<GoalReview>('goal review form', () async {
    final view = await a.read(thread);
    if (!view.hasReview() ||
        view.review.designing ||
        !view.review.hasSurface()) {
      return null;
    }
    return view.review;
  });
  check(
    review.id.isNotEmpty &&
        review.objective == objective &&
        review.surface.fields.length == 1 &&
        review.surface.fields.single.kind == UiKind.SINGLE &&
        review.surface.fields.single.options.length == 2 &&
        review.surface.fields.single.options.first == chosenChoice,
    'PREPARE did not return the bounded single choice review',
  );
  check(
    prepared.goal.id.isEmpty &&
        await control({'action': 'inferences', 'host': 'A'}) ==
            countBeforePrepare + 1,
    'PREPARE started a goal or did not run exactly one design inference',
  );
  final designRequest =
      await control({
            'action': 'inference-at',
            'host': 'A',
            'request': countBeforePrepare + 1,
          })
          as List;
  final designText = designRequest.join('\n');
  check(
    designText.contains('现在只生成简短的中文交互表单') &&
        !designText.contains(oldFile) &&
        !designText.contains(fileSecret) &&
        !designText.contains(path),
    'PREPARE exposed file content or path to the designer',
  );
  final bReview = await b.read(thread);
  check(!bReview.hasReview(), 'B received the A-local goal review');

  var denied = false;
  try {
    await b.request(
      ConversationCommand(
        action: ConversationAction.APPROVE_GOAL,
        thread: thread,
        goalId: review.id,
        answer: _answer(review, action: 1),
        allowFiles: true,
      ),
    );
  } on ChatFailure {
    denied = true;
  }
  check(denied, 'B was allowed to approve A local file review');

  var badSurfaceRejected = false;
  try {
    await a.request(
      ConversationCommand(
        action: ConversationAction.APPROVE_GOAL,
        thread: thread,
        goalId: review.id,
        answer: _answer(review, action: 1, surfaceId: 'wrong-surface'),
        allowFiles: true,
      ),
    );
  } on ChatFailure {
    badSurfaceRejected = true;
  }
  check(badSurfaceRejected, 'stale UI surface was accepted');
  check(
    (await a.read(thread)).review.id == review.id,
    'bad surface consumed the review',
  );

  var hiddenChoiceRejected = false;
  try {
    await a.request(
      ConversationCommand(
        action: ConversationAction.APPROVE_GOAL,
        thread: thread,
        goalId: review.id,
        answer: _answer(review, action: 1, choice: 3),
        allowFiles: true,
      ),
    );
  } on ChatFailure {
    hiddenChoiceRejected = true;
  }
  check(hiddenChoiceRejected, 'unlisted form option was accepted');
  check(
    (await a.read(thread)).review.id == review.id,
    'invalid option consumed the review',
  );

  var missingGrantRejected = false;
  try {
    await a.request(
      ConversationCommand(
        action: ConversationAction.APPROVE_GOAL,
        thread: thread,
        goalId: review.id,
        answer: _answer(review, action: 1),
        allowFiles: false,
      ),
    );
  } on ChatFailure {
    missingGrantRejected = true;
  }
  check(
    missingGrantRejected,
    'form choice substituted for explicit file approval',
  );
  check(
    (await a.read(thread)).review.id == review.id,
    'missing grant consumed the review',
  );

  await control({
    'action': 'replace-review-file',
    'contents': 'EVIDENCE_VERSION_CHANGED_AFTER_REVIEW\n替换后的资料不能沿用旧授权。',
  });
  var staleRejected = false;
  final staleApprovalId = a.newId();
  try {
    await a.request(
      ConversationCommand(
        action: ConversationAction.APPROVE_GOAL,
        thread: thread,
        goalId: review.id,
        answer: _answer(review, action: 1),
        allowFiles: true,
      ),
      id: staleApprovalId,
    );
  } on ChatFailure {
    staleRejected = true;
  }
  check(staleRejected, 'changed file was accepted under its old review');
  await a.request(
    ConversationCommand(
      action: ConversationAction.DISCARD_GOAL,
      thread: thread,
      goalId: review.id,
    ),
  );
  check(
    !(await a.read(thread)).hasReview(),
    'DISCARD left the stale review available',
  );

  await control({
    'action': 'replace-review-file',
    'contents': '$fileSecret\n这段摘录可用于本次目标。',
  });
  final countBeforeFreshPrepare =
      await control({'action': 'inferences', 'host': 'A'}) as int;
  await a.request(
    ConversationCommand(
      action: ConversationAction.PREPARE_GOAL,
      thread: thread,
      text: objective,
      goalOptions: GoalOptions(ask: true, paths: [path]),
    ),
  );
  final freshReview = await _until<GoalReview>('fresh goal review', () async {
    final view = await a.read(thread);
    if (!view.hasReview() ||
        view.review.designing ||
        !view.review.hasSurface()) {
      return null;
    }
    return view.review;
  });
  final countBeforeGoal =
      await control({'action': 'inferences', 'host': 'A'}) as int;
  check(
    countBeforeGoal == countBeforeFreshPrepare + 1,
    'fresh design call count mismatch',
  );

  final bBeforeGoal =
      await control({'action': 'inferences', 'host': 'B'}) as int;
  final approvalId = a.newId();
  final approve = ConversationCommand(
    action: ConversationAction.APPROVE_GOAL,
    thread: thread,
    goalId: freshReview.id,
    answer: _answer(freshReview, action: 1),
    allowFiles: true,
  );
  final approved = await a.request(approve, id: approvalId);
  check(
    approved.goal.id == approvalId &&
        approved.goal.state == GoalState.GOAL_ACTIVE,
    'approval command id was not used as the goal id',
  );
  final doneA = await _until<ConversationView>(
    'approved goal completion on A',
    () async {
      final view = await a.read(thread);
      return view.goal.id == approvalId &&
              view.goal.state == GoalState.GOAL_SUCCEEDED
          ? view
          : null;
    },
  );
  final doneB = await _until<ConversationView>(
    'approved goal completion on B',
    () async {
      final view = await b.read(thread);
      return view.goal.id == approvalId &&
              view.goal.state == GoalState.GOAL_SUCCEEDED
          ? view
          : null;
    },
  );
  check(
    doneA.messages.any((m) => m.text.contains(objective)) &&
        doneA.messages.every((m) => !m.text.contains(path)) &&
        doneB.messages.every((m) => !m.text.contains(path)),
    'approved file excerpt was not shared without its path',
  );
  check(
    await control({'action': 'inferences', 'host': 'B'}) == bBeforeGoal + 1,
    'B did not contribute exactly once',
  );
  final bContribution =
      await control({
            'action': 'inference-at',
            'host': 'B',
            'request': bBeforeGoal + 1,
          })
          as List;
  final contributionText = bContribution.join('\n');
  check(
    contributionText.contains(chosenChoice) &&
        contributionText.contains(fileSecret) &&
        !contributionText.contains(path) &&
        !contributionText.contains(hiddenChoice),
    'B received a path, hidden form option, or missed approved context',
  );
  // A legacy guest still receives its assignment and Host-built model prompt.
  // Its older local protocol omits the new contract in the replicated view.
  final sameBuild = !Platform.environment.containsKey(
    'ONAGENTS_TEST_PEER_HOST',
  );
  for (final view in [doneA, doneB]) {
    final step = view.goal.steps[1];
    final legacyGuest =
        !sameBuild && identical(view, doneB) && !step.hasContract();
    check(
      step.assignment == '核对群里的关键事实并解释依据' &&
          contributionText.contains('本步完成条件：列出事实及其依据') &&
          (legacyGuest ||
              (view.goal.steps.every(
                    (s) => s.hasContract() && s.contract.completion.isNotEmpty,
                  ) &&
                  step.contract.completion == '列出事实及其依据' &&
                  !step.contract.dependenciesOnly)),
      'the dispatched step or the replicated plan lost its input range or completion condition',
    );
  }
  check(
    doneA.inferenceUsage.any(
      (r) =>
          r.task.contains(approvalId) &&
          r.model == 'fixture-model' &&
          r.external &&
          r.calls == 2 &&
          r.missingUsage == 0 &&
          r.inputTokens.toInt() > 0 &&
          r.outputTokens.toInt() > 0,
    ),
    'home did not meter the actual planning and synthesis calls',
  );
  if (sameBuild) {
    check(
      doneB.inferenceUsage.any(
        (r) =>
            r.task.startsWith('远端委派') &&
            r.model == 'fixture-model' &&
            r.missingUsage == 0 &&
            r.calls == 1,
      ),
      'remote execution was not metered on the executing Host',
    );
  }
  check(!doneB.hasReview(), 'B received the local goal review');

  final countsBeforeReplay = <String, int>{
    'A': await control({'action': 'inferences', 'host': 'A'}) as int,
    'B': await control({'action': 'inferences', 'host': 'B'}) as int,
  };
  await a.request(approve, id: approvalId);
  await Future<void>.delayed(const Duration(seconds: 1));
  check(
    await control({'action': 'inferences', 'host': 'A'}) ==
            countsBeforeReplay['A'] &&
        await control({'action': 'inferences', 'host': 'B'}) ==
            countsBeforeReplay['B'],
    'replayed approval launched another inference',
  );

  final beforeRecall =
      await control({'action': 'inferences', 'host': 'A'}) as int;
  await a.request(
    ConversationCommand(
      action: ConversationAction.PREPARE_GOAL,
      thread: thread,
      text: '继续核对上一次完成的成果',
      goalOptions: GoalOptions(recall: true),
    ),
  );
  final recall = await _until<GoalReview>(
    'completed goal memory preview',
    () async {
      final view = await a.read(thread);
      return view.hasReview() && view.review.recall ? view.review : null;
    },
  );
  check(
    recall.memory.contains(objective) && recall.memory.contains('成果'),
    'recall preview omitted the completed goal memory',
  );
  await a.request(
    ConversationCommand(
      action: ConversationAction.DISCARD_GOAL,
      thread: thread,
      goalId: recall.id,
    ),
  );
  await Future<void>.delayed(const Duration(seconds: 1));
  check(
    await control({'action': 'inferences', 'host': 'A'}) == beforeRecall,
    'recall preview or discard ran inference',
  );
  final beforeRevision =
      await control({'action': 'inferences', 'host': 'A'}) as int;
  final revision = ConversationCommand(
    action: ConversationAction.REVISE_GOAL,
    thread: thread,
    goalId: approvalId,
    goalVersion: 1,
    text: '只调整段落顺序。',
  );
  final revisionId = a.newId();
  await a.request(revision, id: revisionId);
  await a.request(revision, id: revisionId);
  Future<ConversationView> revised(ConversationClient client) =>
      _until<ConversationView>(
        'revision after one-time file approval',
        () async {
          final view = await client.read(thread, visibleThrough: 0);
          return view.goal.id == approvalId &&
                  view.goal.state == GoalState.GOAL_SUCCEEDED &&
                  view.goal.editions.length == 2
              ? view
              : null;
        },
      );
  final afterRevision = await Future.wait([revised(a), revised(b)]);
  final revisionPrompt =
      (await control({
                'action': 'inference-at',
                'host': 'A',
                'request': beforeRevision + 1,
              })
              as List)
          .join('\n');
  check(
    await control({'action': 'inferences', 'host': 'A'}) ==
            beforeRevision + 1 &&
        await control({'action': 'inferences', 'host': 'B'}) ==
            countsBeforeReplay['B'] &&
        afterRevision.every(
          (view) =>
              view.goal.editions.length == 2 &&
              view.goal.editions.last.body == view.messages.last.text,
        ) &&
        !revisionPrompt.contains(fileSecret) &&
        !revisionPrompt.contains(path),
    'revision reused file approval, duplicated inference, or diverged across A/B',
  );
  log(
    'PASS  local goal review, one-time file approval, file-free revision, account isolation, and recall preview',
  );
}

/// Freezes a real home Host while its remote worker is offline. The two
/// clients then read the same accepted plan using their own member aliases.
Future<void> exerciseGoalReplan(
  ConversationClient a,
  ConversationClient b,
  Future<dynamic> Function(Map<String, dynamic>) control,
) async {
  const thread = 'group/evidence';
  const marker = 'OLD_GROUP_LINE_ONLY_BEFORE_REPLAN';
  const completion = '交付两条带日期的结论';
  await a.request(
    ConversationCommand(
      action: ConversationAction.SEND_CHAT,
      thread: thread,
      text: marker,
    ),
  );
  await control({'action': 'offline', 'host': 'B'});
  late final String id;
  try {
    final beforeStart =
        await control({'action': 'inferences', 'host': 'A'}) as int;
    final started = await a.request(
      ConversationCommand(
        action: ConversationAction.START_GOAL,
        thread: thread,
        text: '离线后重新规划本次交付',
        executionLimits: InferenceRunLimits(
          calls: 4,
          seconds: 120,
          externalUsdCents: 0,
          urgent: true,
        ),
      ),
    );
    id = started.goal.id;
    final held = await _until<ChatGoal>(
      'unpriced API waits without charging',
      () async {
        final g = (await a.read(thread)).goal;
        return g.id == id && g.paused ? g : null;
      },
    );
    check(
      held.error.contains('外部费用未知') &&
          await control({'action': 'inferences', 'host': 'A'}) == beforeStart,
      'money cap dispatched an unpriced API',
    );
    final budget = ConversationCommand(
      action: ConversationAction.ADJUST_GOAL,
      thread: thread,
      goalId: id,
      adjustment: GoalAdjustment(
        generation: held.generation,
        resume: true,
        confirmCost: true,
      ),
    );
    var deniedPrice = false;
    try {
      await a.request(budget);
    } on ChatFailure {
      deniedPrice = true;
    }
    check(deniedPrice, 'general fee consent replaced the monetary ceiling');
    budget.adjustment
      ..confirmLimits = true
      ..executionLimits = InferenceRunLimits(
        calls: 4,
        seconds: 120,
        urgent: true,
      );
    await a.request(budget);
    final pending = await _until<ChatGoal>(
      'queued remote contribution',
      () async {
        final goal = (await a.read(thread)).goal;
        return goal.id == id && goal.steps[1].pendingSeq != 0 ? goal : null;
      },
    );
    final paused = (await a.request(
      ConversationCommand(
        action: ConversationAction.ADJUST_GOAL,
        thread: thread,
        goalId: id,
        adjustment: GoalAdjustment(generation: pending.generation),
      ),
    )).goal;
    final before = await control({'action': 'inferences', 'host': 'A'}) as int;
    final edit = ConversationCommand(
      action: ConversationAction.ADJUST_GOAL,
      thread: thread,
      goalId: id,
      adjustment: GoalAdjustment(
        generation: paused.generation,
        resume: true,
        step: 2,
        target: 'writer',
        assignment: '补充日期',
        contract: GoalStepContract(
          dependenciesOnly: true,
          completion: completion,
        ),
      ),
    );
    bool denied = false;
    try {
      await a.request(edit);
    } on ChatFailure {
      denied = true;
    }
    check(
      denied &&
          (await a.read(thread)).goal == paused &&
          await control({'action': 'inferences', 'host': 'A'}) == before,
      'an unconfirmed edit changed the plan or dispatched work',
    );
    edit.adjustment.confirmCost = true;
    final commandId = a.newId();
    await a.request(edit, id: commandId);
    await a.request(edit, id: commandId);
    final done = await _until<ChatGoal>(
      'reassigned local completion',
      () async {
        final goal = (await a.read(thread)).goal;
        return goal.id == id && goal.state == GoalState.GOAL_SUCCEEDED
            ? goal
            : null;
      },
    );
    final prompt =
        (await control({
                  'action': 'inference-at',
                  'host': 'A',
                  'request': before + 1,
                })
                as List)
            .join('\n');
    check(
      done.steps[0].attempts == 1 &&
          done.steps[1].attempts == 2 &&
          done.steps[2].attempts == 1 &&
          done.steps[1].memberId == 'writer' &&
          done.resumes == 2 &&
          prompt.contains('本步完成条件：$completion') &&
          prompt.contains('补充日期') &&
          !prompt.contains(marker) &&
          await control({'action': 'inferences', 'host': 'A'}) == before + 2,
      'replan issued duplicate calls, widened the input scope or lost the edited condition',
    );
  } finally {
    await control({'action': 'online', 'host': 'B'});
  }
  final remote = await _until<ChatGoal>(
    'replayed plan on reconnected Host B',
    () async {
      final goal = (await b.read(thread)).goal;
      return goal.id == id && goal.state == GoalState.GOAL_SUCCEEDED
          ? goal
          : null;
    },
  );
  check(
    remote.steps[1].memberId.startsWith('remote/') &&
        remote.steps[1].assignment == '补充日期' &&
        ((Platform.environment.containsKey('ONAGENTS_TEST_PEER_HOST') &&
                !remote.steps[1].hasContract()) ||
            (remote.steps[1].contract.dependenciesOnly &&
                remote.steps[1].contract.completion == completion)),
    'reconnected peer lost the accepted plan',
  );
  log(
    'PASS  two desktop Hosts, enforced monetary ceiling, explicit unpriced budget, offline reservation, explicit replan approval, narrowed model input and durable remote step contract',
  );
}
