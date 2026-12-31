import 'dart:async';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'smoke_support.dart';

Future<void> exerciseWorkspaceQueue(
  String socket,
  Future<dynamic> Function(Map<String, dynamic>) fixture,
) async {
  Future<Snapshot> view() =>
      ok(socket, command(Operation.SYNC)).then((r) => r.snapshot);
  Future<void> until(String label, Future<bool> Function() condition) async {
    final until = DateTime.now().add(const Duration(seconds: 55));
    while (DateTime.now().isBefore(until)) {
      if (await condition()) return;
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    throw TimeoutException(label);
  }

  await ok(
    socket,
    command(
      Operation.SAVE_MEMBER,
      member: Member(name: '本机编辑', instructions: '简洁回复', avatar: 1),
    ),
  );
  final recipient = (await view()).taskRecipient.binding;
  Command start(
    String label, {
    bool urgent = false,
    int? cents,
    int seconds = 60,
  }) => command(Operation.START, text: label, expectedRecipient: recipient)
    ..executionLimits = InferenceRunLimits(
      calls: 4,
      seconds: seconds,
      urgent: urgent,
      externalUsdCents: cents,
    );
  Future<int> calls() async =>
      await fixture({'action': 'inferences', 'host': 'A'}) as int;
  final before = await calls();
  await fixture({'action': 'hold'});
  final hold = start('Q_HOLD'),
      normal = start('Q_NORMAL'),
      h1 = start('Q_HIGH1', urgent: true),
      h2 = start('Q_HIGH2', urgent: true),
      h3 = start('Q_HIGH3', urgent: true),
      cancel = start('Q_CANCEL');
  try {
    await ok(socket, hold);
    await until(
      'first request running',
      () async => await calls() == before + 1,
    );
    for (final c in [normal, h1, h2, h3, cancel]) {
      await ok(socket, c);
    }
    final snapshot = await view();
    final rows = snapshot.inferenceQueue.rows.where(
      (r) => r.taskId == 0 && !r.ended,
    );
    check(
      rows.length == 5 && await calls() == before + 1,
      'queue exceeded the single slot',
    );
    final item = rows.singleWhere((r) => r.id == cancel.commandId);
    final stop = command(Operation.INFERENCE_QUEUE)
      ..queueControl = InferenceQueueControl(
        id: item.id,
        revision: item.revision,
        cancel: true,
      );
    await ok(socket, stop);
    await ok(socket, stop);
    await ok(socket, h1);
  } finally {
    await fixture({'action': 'release'});
  }
  await until(
    'four queued completions',
    () async => await calls() == before + 5 && (await view()).busyTask == 0,
  );
  final order = <String>[];
  for (var i = 1; i <= 5; i++) {
    final texts =
        (await fixture({
                  'action': 'inference-at',
                  'host': 'A',
                  'request': before + i,
                })
                as List)
            .join('\n');
    order.add(
      [
        hold,
        h1,
        h2,
        normal,
        h3,
        cancel,
      ].singleWhere((c) => texts.contains(c.text)).text,
    );
  }
  check(
    order.join(',') == 'Q_HOLD,Q_HIGH1,Q_HIGH2,Q_NORMAL,Q_HIGH3',
    'unfair queue order $order',
  );
  final capped = start('Q_PRICE', cents: 0);
  await ok(socket, capped);
  final paused = (await view()).inferenceQueue.rows.singleWhere(
    (r) => r.id == capped.commandId,
  );
  check(
    paused.paused &&
        paused.reason.contains('价格未知') &&
        await calls() == before + 5,
    'unpriced endpoint used a finite budget',
  );
  final change = command(Operation.INFERENCE_QUEUE)
    ..queueControl = InferenceQueueControl(
      id: paused.id,
      revision: paused.revision,
      recipient: recipient,
      limits: InferenceRunLimits(calls: 2, seconds: 60),
      confirm: false,
    );
  check(
    (await send(socket, change)).error.isNotEmpty,
    'accepted unconfirmed budget',
  );
  change.queueControl.confirm = true;
  await ok(socket, change);
  await ok(socket, change);
  await until(
    'explicitly unpriced run',
    () async => await calls() == before + 6 && (await view()).busyTask == 0,
  );
  final timed = start('Q_TIME', seconds: 2);
  await fixture({'action': 'hold'});
  try {
    final task = (await ok(socket, timed)).snapshot.selected.row.id;
    await until(
      'timed request entered provider',
      () async => await calls() == before + 7,
    );
    final running = (await ok(
      socket,
      command(Operation.SYNC, task: task),
    )).snapshot.inferenceQueue.rows.singleWhere((r) => r.id == timed.commandId);
    final editActive = command(Operation.INFERENCE_QUEUE)
      ..queueControl = InferenceQueueControl(
        id: running.id,
        revision: running.revision,
        recipient: recipient,
        confirm: true,
        limits: InferenceRunLimits(calls: 4, seconds: 60),
      );
    check(
      (await send(socket, editActive)).error.contains('正在执行'),
      'in-flight budget changed',
    );
    await until('timed request interrupted and paused', () async {
      final v = (await send(
        socket,
        command(Operation.SYNC, task: task),
      )).snapshot;
      return v.busyTask == 0 &&
          v.inferenceQueue.rows.any(
            (r) =>
                r.id == timed.commandId && r.paused && r.reason.contains('时限'),
          );
    });
  } finally {
    await fixture({'action': 'release'});
  }
  final once = start('Q_ONCE')..executionLimits.calls = 1;
  final taskId = (await ok(socket, once)).snapshot.selected.row.id;
  await until(
    'first call finishes',
    () async => await calls() == before + 8 && (await view()).busyTask == 0,
  );
  final doc = (await ok(
    socket,
    command(Operation.SYNC, task: taskId),
  )).snapshot.selected;
  final revise = command(
    Operation.REVISE,
    task: taskId,
    revision: doc.row.revision,
    draft: doc.drafts.last.version,
    text: '请精简初稿。',
    expectedRecipient: recipient,
  );
  check(
    (await send(socket, revise)).error.contains('次数上限') &&
        await calls() == before + 8,
    'second call escaped one-call limit',
  );
  final row = (await ok(
    socket,
    command(Operation.SYNC, task: taskId),
  )).snapshot.inferenceQueue.rows.singleWhere((r) => r.id == once.commandId);
  await ok(
    socket,
    command(Operation.INFERENCE_QUEUE)
      ..queueControl = InferenceQueueControl(
        id: row.id,
        revision: row.revision,
        recipient: recipient,
        confirm: true,
        limits: InferenceRunLimits(calls: 2, seconds: 60),
      ),
  );
  await ok(socket, revise);
  await until(
    'approved additional call finishes',
    () async => await calls() == before + 9 && (await view()).busyTask == 0,
  );
  await fixture({'action': 'hold'});
  final old = start('Q_PINNED'), waiting = start('Q_STALE');
  try {
    await ok(socket, old);
    await until(
      'old model entered provider',
      () async => await calls() == before + 10,
    );
    await ok(socket, waiting);
    await fixture({'action': 'change-fixture-model'});
  } finally {
    await fixture({'action': 'release'});
  }
  await until(
    'changed recipient retired waiting request',
    () async => (await view()).inferenceQueue.rows.any(
      (r) => r.id == waiting.commandId && r.ended && r.reason.contains('接收方'),
    ),
  );
  check(
    await calls() == before + 10,
    'queued prompt went to a different model',
  );
  final seen = await view();
  check(
    seen.inferenceUsage.any(
      (r) =>
          r.member == '本机编辑' &&
          r.model == 'fixture-model' &&
          r.external &&
          r.missingUsage == 0,
    ),
    'missing frozen provider usage',
  );
  log(
    'PASS  real desktop workspace queue: single slot, bounded priority, cancellation/replay, unpriced budget consent, in-flight timeout, confirmed call limit increase, model change before dispatch',
  );
}
