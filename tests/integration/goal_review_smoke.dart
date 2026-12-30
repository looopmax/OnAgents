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
