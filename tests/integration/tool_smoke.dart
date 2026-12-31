// IPC driver for check_task_tools.py. All files and providers are fixtures.
import 'dart:io';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'smoke_support.dart';

Future<void> main(List<String> args) async {
  final root = Directory(args.first);
  final socket = args.length > 1 ? args[1] : '${root.path}/host.sock';
  final config = '${root.path}/model-provider.json';
  final initial = args.length >= 3
      ? await waitForFixtureProvider(socket, args[2])
      : await waitFor(socket, (r) => r.hasSnapshot(), 'host ready');
  final target = initial.snapshot.taskRecipient;
  check(initial.snapshot.capabilities.taskTools, 'tool capability missing');
  check(
    target.external && target.label.startsWith('http://127.0.0.1:'),
    'expected loopback recipient',
  );
  await ok(
    socket,
    command(
      Operation.SAVE_MEMBER,
      member: Member(name: '核算员', instructions: '根据批准资料核算座位总数。'),
    ),
  );
  final declinedTask = selected(
    await ok(
      socket,
      command(
        Operation.START,
        paths: ['${root.path}/private-file.txt'],
        text: '拒绝后不得读取资料或调用模型',
        expectedRecipient: target.binding,
        tools: TaskTools(documents: true),
      ),
    ),
  );
  check(
    declinedTask.row.stage == Stage.WAITING && declinedTask.attempts == 0,
    'declined task did not wait for approval',
  );
  final decline = await send(
    socket,
    command(
      Operation.DECLINE,
      task: declinedTask.row.id,
      revision: declinedTask.row.revision,
    ),
  );
  check(decline.error.isEmpty, 'decline failed: ${decline.error}');
  final declined = selected(decline);
  check(
    declined.row.stage == Stage.DECLINED && declined.attempts == 0,
    'declined task continued execution',
  );
  check(
    decline.snapshot.session.recentEvents
            .where((e) => e.kind == SessionEventKind.GRANT_DENIED)
            .length ==
        1,
    'decline was not recorded exactly once',
  );
  if (args.length == 4) {
    final denied = await send(
      socket,
      command(
        Operation.START,
        paths: [args[3]],
        text: '不应获得容器外的测试文件',
        expectedRecipient: target.binding,
        tools: TaskTools(documents: true),
      ),
    );
    if (denied.error.isEmpty) {
      final unapprovedTask = selected(denied);
      check(
        unapprovedTask.row.stage == Stage.WAITING &&
            unapprovedTask.attempts == 0,
        'unapproved source ran before its read grant',
      );
      final rejectedGrant = await send(
        socket,
        command(
          Operation.APPROVE,
          task: unapprovedTask.row.id,
          revision: unapprovedTask.row.revision,
          expectedRecipient: target.binding,
        ),
      );
      check(
        rejectedGrant.error.contains('不能打开所选路径'),
        'sandbox allowed an unselected file: ${rejectedGrant.error}',
      );
      final unchanged = selected(
        await ok(socket, command(Operation.SYNC, task: unapprovedTask.row.id)),
      );
      check(
        unchanged.row.stage == Stage.WAITING && unchanged.attempts == 0,
        'rejected sandbox read changed task execution',
      );
    } else {
      check(
        denied.error.contains('不能打开所选路径'),
        'unexpected sandbox result: ${denied.error}',
      );
    }
  }
  final task = selected(
    await ok(
      socket,
      command(
        Operation.START,
        paths: ['${root.path}/private-file.txt'],
        text: '核算蓝区座位',
        expectedRecipient: target.binding,
        tools: TaskTools(calculation: true, documents: true),
      ),
    ),
  );
  check(
    task.row.stage == Stage.WAITING && task.attempts == 0,
    'ran without approval',
  );
  Command grant(String? binding) => command(
    Operation.APPROVE,
    task: task.row.id,
    revision: task.row.revision,
    expectedRecipient: binding,
  );

  File('${root.path}/active.json').renameSync(config);
  for (final stale in [target.binding, null]) {
    final response = await send(socket, grant(stale));
    check(response.error.contains('接收方'), 'unverified approval succeeded');
  }
  final next = (await ok(
    socket,
    command(Operation.SYNC, task: task.row.id),
  )).snapshot;
  final active = next.taskRecipient;
  check(
    active.label != target.label &&
        next.selected.row.stage == Stage.WAITING &&
        next.selected.attempts == 0,
    'stale approval changed state',
  );
  final approval = grant(active.binding);
  await ok(socket, approval);
  final replayed = await send(socket, approval);
  check(replayed.error.isEmpty, 'same approval command was not idempotent');
  final secondApproval = await send(socket, grant(active.binding));
  check(
    secondApproval.error.isNotEmpty,
    'a distinct repeated approval was accepted',
  );
  // The fixture holds the first request until SYNC confirms a real reload.
  File('${root.path}/after.json').renameSync(config);
  final updated = await waitFor(
    socket,
    (r) => r.snapshot.taskRecipient.label != active.label,
    'provider changed',
  );
  check(updated.snapshot.taskRecipient.label == target.label, 'wrong provider');
  check(
    updated.snapshot.selected.row.stage == Stage.RUNNING,
    'grant not active',
  );
  File('${root.path}/resume').writeAsStringSync('ready');
  final result = await waitFor(socket, (r) {
    final task = r.snapshot.selected;
    check(!task.partial.contains('OA_TOOL'), 'raw tool command previewed');
    return task.row.stage == Stage.REVIEW;
  }, 'draft ready');
  final draft = selected(result);
  check(
    draft.attempts == 4 && draft.drafts.single.text == '合计 42 席。',
    'missing result',
  );
  final trace = draft.toolEvents;
  check(
    trace.length == 3 &&
        trace[0].kind == ToolKind.FIND_IN_DOCUMENT &&
        trace[1].kind == ToolKind.READ_LINES &&
        trace[2].kind == ToolKind.CALCULATE,
    'invalid tool order',
  );
  for (final (i, event) in trace.indexed) {
    check(
      event.outcome == ToolOutcome.TOOL_SUCCEEDED &&
          event.attempt == i + 1 &&
          event.created > 0 &&
          event.inputTokens > 0 &&
          event.outputTokens > 0,
      'missing audit',
    );
  }
  check(
    result.snapshot.session.recentEvents
            .where((e) => e.kind == SessionEventKind.GRANT_ALLOWED)
            .length ==
        1,
    'unexpected grant count',
  );
  check(
    !draft.toString().contains('OA_TOOL') && !draft.toString().contains('蓝色座位'),
    'raw tool material in task',
  );

  final nextTask = selected(
    await ok(
      socket,
      command(
        Operation.START,
        expectedRecipient: updated.snapshot.taskRecipient.binding,
        text: '用新模型回复确认。',
      ),
    ),
  );
  final finalReply = await waitFor(
    socket,
    (r) =>
        r.snapshot.selected.row.id == nextTask.row.id &&
        r.snapshot.selected.row.stage == Stage.REVIEW,
    'new generation routed',
  );
  check(
    selected(finalReply).drafts.single.text.contains('after'),
    'provider was frozen beyond grant',
  );
}
