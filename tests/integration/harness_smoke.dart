// End-to-end test using the real socket, database, client codec and local
// inference worker. Questions, control kinds and labels are never fixtures.
import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'smoke_support.dart';

UiEvent _answer(UiSurface surface) {
  final event = UiEvent(version: 1, surfaceId: surface.id, action: 1);
  for (final field in surface.fields) {
    final value = UiAnswer(fieldId: field.id);
    switch (field.kind) {
      case UiKind.SINGLE:
      case UiKind.MULTIPLE:
        value.selection = UiSelection(indices: [1]);
      case UiKind.TOGGLE:
        value.checked = false;
      case UiKind.TEXT:
      case UiKind.PARAGRAPH:
        value.text = '时间灵活';
      case UiKind.NOTE:
        continue;
      default:
        throw StateError('unknown field kind');
    }
    event.answers.add(value);
  }
  return event;
}

Future<void> exerciseHarness(
  String socket,
  Future<void> Function() restart,
) async {
  final start = command(
    Operation.START,
    text: '帮我准备读书会，收集成员想聊的话题（多选）、人数和其他建议。最后用一句话概括安排。',
  )..requestInput = true;
  final first = selected(await ok(socket, start));
  final sessionId = first.row.sessionId;
  check(sessionId > 0 && first.attempts == 1, 'initial call was not reserved');
  final asked = await waitFor(
    socket,
    (r) => r.snapshot.selected.row.stage == Stage.NEEDS_INPUT,
    'waiting for interaction',
  );
  final question = selected(asked);
  final surface = question.interaction.surface;
  check(
    question.drafts.isEmpty &&
        surface.id.isNotEmpty &&
        surface.version == 1 &&
        surface.actions.isNotEmpty &&
        !question.interaction.hasResponse(),
    'invalid question or premature draft',
  );
  log('generated fields ${surface.fields.map((f) => f.kind.name).join(", ")}');
  await restart();
  final resumed = await waitFor(
    socket,
    (r) => r.snapshot.hasSelected(),
    'question recovered',
  );
  check(
    selected(resumed) == question &&
        resumed.snapshot.session.sequence == asked.snapshot.session.sequence,
    'resuming a question changed its contents or replayed a call',
  );
  final answer = command(
    Operation.SUBMIT_INPUT,
    task: question.row.id,
    revision: question.row.revision,
  )..uiEvent = _answer(surface);
  final stale = answer.deepCopy()
    ..commandId = id()
    ..uiEvent.surfaceId = 'stale';
  check((await send(socket, stale)).error.isNotEmpty, 'stale surface accepted');
  final submitted = await ok(socket, answer);
  final replay = await ok(socket, answer);
  check(
    selected(replay).attempts == 2 &&
        replay.snapshot.session.sequence == submitted.snapshot.session.sequence,
    'answer replay ran another inference',
  );

  Future<Reply> accept(int taskId, int count) async {
    final review = selected(
      await waitFor(
        socket,
        (r) =>
            r.snapshot.selected.row.id == taskId &&
            r.snapshot.selected.row.stage == Stage.REVIEW,
        'draft $count ready',
      ),
    );
    check(
      review.row.sessionId == sessionId &&
          review.drafts.length == 1 &&
          review.drafts.single.text.trim().isNotEmpty,
      'wrong session or empty draft',
    );
    if (count == 1) {
      check(
        review.interaction.response == answer.uiEvent && review.attempts == 2,
        'draft lost its interaction',
      );
    }
    final accepted = await ok(
      socket,
      command(
        Operation.ACCEPT,
        task: taskId,
        revision: review.row.revision,
        draft: 1,
      ),
    );
    check(
      accepted.snapshot.session.acceptedTurns == count &&
          accepted.snapshot.session.canContinue,
      'invalid continuation point',
    );
    return accepted;
  }

  var latest = await accept(first.row.id, 1);
  final original = selected(latest);
  for (var turn = 2; turn <= 4; turn++) {
    final previous = selected(latest);
    final next = command(
      Operation.START,
      revision: previous.row.revision,
      text: '围绕刚才的主题，给出第$turn个讨论问题，只写一个短句。',
    )..continueFrom = previous.row.id;
    latest = await accept(selected(await ok(socket, next)).row.id, turn);
  }
  final view = latest.snapshot.session;
  check(
    view.compactedTurns > 0 &&
        view.recentEvents.any(
          (event) => event.kind == SessionEventKind.COMPACTED,
        ),
    'no compaction recorded',
  );
  await restart();
  final restored = await waitFor(
    socket,
    (r) => r.snapshot.hasSelected(),
    'history recovered',
  );
  check(
    restored.snapshot.session == view,
    'session cursor or memory counts changed',
  );
  final old = await ok(socket, command(Operation.SYNC, task: original.row.id));
  check(
    selected(old) == original && !old.snapshot.session.canContinue,
    'compaction rewrote history or enabled a stale branch',
  );
  log(
    '${view.acceptedTurns} accepted, ${view.compactedTurns} compacted, '
    '${view.sequence} events, first turn preserved',
  );
}

/// A semantic test with the release GGUF. No mocked model or HTTP service.
Future<void> exerciseTools(String socket) async {
  final start = await ok(
    socket,
    command(
      Operation.SAVE_MEMBER,
      member: Member(name: '核算员', instructions: '需要计算时先用工具获取准确结果，再核对作答。'),
    ),
  );
  final recipient = start.snapshot.taskRecipient;
  check(
    start.snapshot.capabilities.taskTools &&
        !recipient.external &&
        recipient.binding.isNotEmpty,
    'expected local model with tools',
  );
  await ok(
    socket,
    command(
      Operation.START,
      text: '请使用 calculate 工具，把 1234 乘以 56。拿到工具结果后，只回复最终的十进制整数。',
      tools: TaskTools(calculation: true),
      expectedRecipient: recipient.binding,
    ),
  );
  final ready = await waitFor(
    socket,
    (r) => r.snapshot.selected.row.stage == Stage.REVIEW,
    'tool result received',
  );
  final task = selected(ready);
  check(
    task.toolEvents.isNotEmpty &&
        task.toolEvents.every(
          (e) =>
              e.kind == ToolKind.CALCULATE &&
              e.outcome == ToolOutcome.TOOL_SUCCEEDED,
        ),
    'model did not use the granted calculation tool',
  );
  check(
    task.attempts == task.toolEvents.length + 1 &&
        task.drafts.single.text.replaceAll(',', '').contains('69104'),
    'local answer disagreed with the integer result',
  );
  log(
    'local tool execution verified, ${task.toolEvents.length} calculation(s)',
  );
}
