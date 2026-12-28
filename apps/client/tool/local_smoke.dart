// Run from apps/client: dart run tool/local_smoke.dart /abs/host /abs/model.gguf
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:onagents/local/generated/local.pb.dart';
import 'package:onagents/local/native_io.dart';
import 'package:onagents/local/transport.dart' show HarnessUnavailable;
import 'package:onagents/local/prompts.dart';

final random = Random.secure();

String id() =>
    List.generate(16, (_) => random.nextInt(16).toRadixString(16)).join();
void check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

void log(String message) => stdout.writeln('[local-smoke] $message');

Future<Reply> send(String socketPath, Command command) =>
    NativeTransport('', socketPath).request(command);

Command command(
  Operation op, {
  int task = 0,
  int revision = 0,
  int draft = 0,
  Member? member,
  Team? team,
  String text = '',
  List<String> paths = const [],
  String? commandId,
}) => Command(
  version: 2,
  commandId: commandId ?? id(),
  operation: op,
  taskId: task,
  revision: revision,
  draftVersion: draft,
  member: member,
  team: team,
  text: text,
  paths: paths,
);

Future<Reply> ok(String socket, Command cmd) async {
  final reply = await send(socket, cmd);
  check(
    reply.error.isEmpty,
    '${cmd.operation.name} failed (Host returned an error)',
  );
  log('${cmd.operation.name} ok');
  return reply;
}

Future<Reply> waitFor(
  String socket,
  bool Function(Reply) done,
  String label,
) async {
  final end = DateTime.now().add(const Duration(minutes: 4));
  while (DateTime.now().isBefore(end)) {
    try {
      final reply = await send(socket, command(Operation.SYNC));
      check(reply.error.isEmpty, 'SYNC failed (Host returned an error)');
      if (reply.snapshot.model.error.isNotEmpty) {
        throw StateError(reply.snapshot.model.error);
      }
      if (reply.snapshot.selected.error.isNotEmpty) {
        throw StateError(reply.snapshot.selected.error);
      }
      if (done(reply)) {
        log(label);
        return reply;
      }
    } on HarnessUnavailable {
      // Startup and restart may take a moment to bind the private socket.
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }
  throw TimeoutException('timed out waiting for $label');
}

Task selected(Reply r) {
  check(r.hasSnapshot() && r.snapshot.hasSelected(), 'no selected task');
  return r.snapshot.selected;
}

// Regression from manual testing: the first draft called a before/after metric
// a "plan", then lost the metric entirely while moving the risk up.
Future<void> weeklyReport(String socket, Directory root) async {
  await ok(
    socket,
    command(
      Operation.SAVE_MEMBER,
      member: Member(
        name: defaultMemberName,
        instructions: defaultMemberInstructions,
      ),
    ),
  );
  final notes = File('${root.path}/release.md');
  await notes.writeAsString('''项目代号：ASTER-7481
计划周四发布，实际在周五完成发布。
本周把冷启动耗时从 3 秒降至 2 秒。
风险：尚未完成回滚演练。
下一步：下周二进行回滚演练。
''');
  var task = selected(
    await ok(
      socket,
      command(Operation.START, text: weeklyGoal, paths: [notes.path]),
    ),
  );
  final id = task.row.id;
  for (var version = 1; version <= 2; version++) {
    check(
      task.row.stage == Stage.WAITING && task.attempts == version - 1,
      'the report needs one grant per version',
    );
    await ok(
      socket,
      command(Operation.APPROVE, task: id, revision: task.row.revision),
    );
    task = selected(
      await waitFor(socket, (reply) {
        final t = reply.snapshot.selected;
        return t.row.id == id &&
            t.row.stage == Stage.REVIEW &&
            t.drafts.length == version;
      }, 'weekly report v$version'),
    );
    final text = task.drafts.last.text.replaceAll(RegExp(r'\s'), '');
    check(
      ['ASTER-7481', '周四', '周五', '下周二', '回滚演练', '冷启动'].every(text.contains) &&
          text.contains('从3秒降至2秒') &&
          text.indexOf('周四') < text.indexOf('周五') &&
          text.contains('风险') &&
          ((text.indexOf('风险') < text.indexOf('冷启动')) == (version == 2)),
      'report v$version lost or reordered dates, a metric, or the risk incorrectly',
    );
    if (version == 1) {
      task = selected(
        await ok(
          socket,
          command(
            Operation.REVISE,
            task: id,
            revision: task.row.revision,
            draft: version,
            text: '第一行保留项目代号，然后先写风险和下一步，最后写本周进展，保留计划和实际时间、数据变化。',
          ),
        ),
      );
    }
  }
  log(
    'both weekly reports retained the code, dates and numeric change, with risk moved up in v2',
  );
}

Future<void> main(List<String> args) async {
  check(
    args.length == 2 || (args.length == 3 && args.last == '--team-only'),
    'usage: dart run tool/local_smoke.dart /abs/host /abs/model.gguf [--team-only]',
  );
  final host = File(args[0]);
  final model = File(args[1]);
  check(
    host.isAbsolute && await host.exists(),
    'Host path must be an existing absolute file',
  );
  check(
    model.isAbsolute && await model.exists(),
    'GGUF path must be an existing absolute file',
  );
  final root = await Directory.systemTemp.createTemp('oa-test-');
  final data = Directory('${root.path}/xdg');
  await data.create();
  final socketPath = '${root.path}/.local/share/onagents/host.sock';
  Process? process;
  try {
    Future<void> startHost() async {
      process = await Process.start(
        host.path,
        const [],
        environment: {
          ...Platform.environment,
          'HOME': root.path,
          'XDG_DATA_HOME': data.path,
        },
      );
      process!.stdout.transform(const SystemEncoding().decoder).listen((_) {});
      process!.stderr.transform(const SystemEncoding().decoder).listen((_) {});
      process!.exitCode.then((code) => log('Host exited ($code)'));
    }

    Future<void> stopProcess() async {
      final p = process;
      if (p == null) return;
      try {
        await p.exitCode.timeout(const Duration(seconds: 10));
      } on TimeoutException {
        p.kill(ProcessSignal.sigterm);
        try {
          await p.exitCode.timeout(const Duration(seconds: 3));
        } on TimeoutException {
          p.kill(ProcessSignal.sigkill);
          await p.exitCode.timeout(const Duration(seconds: 3));
        }
      }
      process = null;
    }

    await startHost();
    final initial = await waitFor(
      socketPath,
      (r) => r.hasSnapshot(),
      'Host ready',
    );
    check(
      (!initial.snapshot.hasModel() ||
              initial.snapshot.model.stage == InstallStage.MISSING) &&
          !initial.snapshot.hasMember() &&
          initial.snapshot.history.isEmpty,
      'fresh Host did not start empty',
    );
    await ok(
      socketPath,
      command(
        Operation.SAVE_MEMBER,
        member: Member(
          name: '周报编辑',
          instructions: '保留项目代号，只依据提供的记录写作。',
          avatar: 0,
        ),
      ),
    );
    await ok(socketPath, command(Operation.IMPORT_MODEL, text: model.path));
    await waitFor(
      socketPath,
      (r) =>
          r.snapshot.hasModel() && r.snapshot.model.stage == InstallStage.READY,
      'model READY',
    );

    Future<void> checkTeamAndRestart() async {
      await teamReport(socketPath, root);
      await ok(socketPath, command(Operation.STOP_HOST));
      await stopProcess();
      await startHost();
      final restored = await waitFor(
        socketPath,
        (r) => r.snapshot.hasSelected() && r.snapshot.selected.hasTeam(),
        'team recovered',
      );
      final task = restored.snapshot.selected;
      check(
        task.row.stage == Stage.ACCEPTED &&
            task.row.teamName.isNotEmpty &&
            task.row.teamName == task.team.name &&
            task.attempts == 8 &&
            restored.snapshot.pendingByTeam.isEmpty &&
            task.drafts.length == 2 &&
            task.drafts.every(
              (d) => d.turns.length == 3 && d.turns.first.citations.length == 5,
            ),
        'restart lost accepted team state, exchanges or evidence',
      );
    }

    if (args.length == 3) {
      await checkTeamAndRestart();
      await ok(socketPath, command(Operation.STOP_HOST));
      await stopProcess();
      log('PASS');
      return;
    }

    final marker = 'WEEK-${id().substring(0, 8).toUpperCase()}';
    final note = File('${root.path}/weekly.txt');
    await note.writeAsString('''项目代号为 $marker。
进展：已完成缓存迁移，缩短了启动时间。
下周计划：验证恢复行为。
''');
    var reply = await ok(
      socketPath,
      command(
        Operation.START,
        text: '写一份简短周报，第一行完整抄写项目代号，再写本周进展与下周计划。',
        paths: [note.path],
      ),
    );
    var task = selected(reply);
    check(
      task.row.stage == Stage.WAITING && task.sources.length == 1,
      'START did not create a one-source WAITING task',
    );
    final taskId = task.row.id;
    reply = await waitFor(
      socketPath,
      (r) =>
          r.snapshot.hasSelected() &&
          r.snapshot.selected.row.id == taskId &&
          r.snapshot.selected.row.stage == Stage.WAITING,
      'task WAITING',
    );
    task = selected(reply);

    final approveId = id();
    final approve = command(
      Operation.APPROVE,
      task: taskId,
      revision: task.row.revision,
      commandId: approveId,
    );
    await ok(socketPath, approve);
    reply = await waitFor(
      socketPath,
      (r) =>
          r.snapshot.hasSelected() &&
          r.snapshot.selected.row.id == taskId &&
          r.snapshot.selected.row.stage == Stage.REVIEW &&
          r.snapshot.selected.drafts.isNotEmpty,
      'first draft REVIEW',
    );
    task = selected(reply);
    check(
      task.drafts.length == 1 && task.drafts.single.text.contains(marker),
      'first model reply must contain the project code and be the only draft',
    );
    final first = task.drafts.single.text;
    check(
      first.contains('缓存迁移') &&
          first.contains('恢复') &&
          first.indexOf('缓存迁移') < first.indexOf('恢复'),
      'first draft lost source facts or their order',
    );
    log('first draft preserved the project code and both source facts');

    final stale = await send(
      socketPath,
      command(Operation.DECLINE, task: taskId, revision: task.row.revision - 1),
    );
    check(stale.error.isNotEmpty, 'stale revision was accepted');
    log('stale revision rejected');
    final duplicate = await send(socketPath, approve);
    check(duplicate.error.isEmpty, 'duplicate command id was not deduplicated');
    reply = await send(socketPath, command(Operation.SYNC, task: taskId));
    task = selected(reply);
    check(
      task.drafts.length == 1 && task.row.stage == Stage.REVIEW,
      'duplicate approval produced another result or changed stage',
    );
    log('duplicate command kept one draft');

    reply = await ok(
      socketPath,
      command(
        Operation.REVISE,
        task: taskId,
        revision: task.row.revision,
        draft: task.drafts.last.version,
        text: '第一行保留完整项目代号，改为先写下周计划，再写本周进展。',
      ),
    );
    task = selected(reply);
    check(
      task.row.stage == Stage.WAITING && task.attempts == 1,
      'revision did not wait for a new grant',
    );
    final revision = task.row.revision;
    await ok(
      socketPath,
      command(
        Operation.APPROVE,
        task: taskId,
        revision: revision,
        draft: task.drafts.last.version,
      ),
    );
    reply = await waitFor(
      socketPath,
      (r) =>
          r.snapshot.hasSelected() &&
          r.snapshot.selected.row.id == taskId &&
          r.snapshot.selected.row.stage == Stage.REVIEW &&
          r.snapshot.selected.drafts.length == 2,
      'revised draft REVIEW',
    );
    task = selected(reply);
    check(
      task.drafts.last.text.contains(marker),
      'revised reply lost the project code',
    );
    check(
      task.drafts.first.text != task.drafts.last.text,
      'revised draft must be different from the original',
    );
    final revised = task.drafts.last.text;
    check(
      revised.contains('缓存迁移') &&
          revised.contains('恢复') &&
          revised.indexOf('恢复') < revised.indexOf('缓存迁移'),
      'revision did not put the next step first',
    );
    log('revision preserved the project code and reordered the two facts');
    final oldAccept = await send(
      socketPath,
      command(
        Operation.ACCEPT,
        task: taskId,
        revision: task.row.revision,
        draft: task.drafts.first.version,
      ),
    );
    check(
      oldAccept.error.isNotEmpty,
      'accepting an old draft version was allowed',
    );
    log('old draft version rejected');
    reply = await ok(
      socketPath,
      command(
        Operation.ACCEPT,
        task: taskId,
        revision: task.row.revision,
        draft: task.drafts.last.version,
      ),
    );
    check(
      selected(reply).row.stage == Stage.ACCEPTED,
      'latest draft was not accepted',
    );
    log('latest draft accepted');

    await ok(socketPath, command(Operation.STOP_HOST));
    await stopProcess();
    await startHost();
    reply = await waitFor(
      socketPath,
      (r) => r.snapshot.hasSelected() && r.snapshot.selected.row.id == taskId,
      'Host restarted',
    );
    task = selected(reply);
    check(
      task.row.stage == Stage.ACCEPTED &&
          task.drafts.length == 2 &&
          task.drafts.last.text.contains(marker),
      'history did not recover after restart',
    );
    log('restart recovered accepted history');
    await weeklyReport(socketPath, root);
    await checkTeamAndRestart();
    await ok(socketPath, command(Operation.STOP_HOST));
    await stopProcess();
    log('PASS');
  } finally {
    final p = process;
    if (p != null) {
      p.kill(ProcessSignal.sigterm);
      try {
        await p.exitCode.timeout(const Duration(seconds: 3));
      } on TimeoutException {
        p.kill(ProcessSignal.sigkill);
        try {
          await p.exitCode.timeout(const Duration(seconds: 3));
        } on TimeoutException {
          log('Host did not exit after SIGKILL');
        }
      }
    }
    await root.delete(recursive: true);
  }
}

// Synthetic sources only. Every fact, quote and line can be checked locally.
Future<void> teamReport(String socket, Directory root) async {
  final group = newLocalTeam(
    Member(name: defaultMemberName, instructions: defaultMemberInstructions),
  );
  final saved = await ok(socket, command(Operation.SAVE_TEAM, team: group));
  final team = saved.snapshot.teams.single;
  final lines = [
    ['项目代号：ASTER-7481', '计划周四发布，实际在周五完成发布。'],
    ['本周把冷启动耗时从 3 秒降至 2 秒。'],
    ['风险：尚未完成回滚演练。', '下一步：下周二进行回滚演练。'],
  ];
  final paths = <String>[];
  for (var n = 0; n < lines.length; n++) {
    final file = File('${root.path}/记录-$n.md');
    await file.writeAsString(lines[n].join('\n'));
    paths.add(file.path);
  }
  var task = selected(
    await ok(
      socket,
      command(
        Operation.START,
        team: Team(id: team.id, revision: team.revision),
        text: weeklyGoal,
        paths: paths,
      ),
    ),
  );
  final taskId = task.row.id;
  for (var version = 1; version <= 2; version++) {
    check(
      task.row.stage == Stage.WAITING &&
          task.turns.isEmpty &&
          task.attempts == (version - 1) * 4 &&
          task.team.id == team.id,
      'team must wait for a fresh grant',
    );
    final approval = command(
      Operation.APPROVE,
      task: taskId,
      revision: task.row.revision,
    );
    await ok(socket, approval);
    final seen = <Step>{};
    task = selected(
      await waitFor(socket, (reply) {
        final t = reply.snapshot.selected;
        if (t.row.stage == Stage.RUNNING && seen.add(t.step)) {
          log('${t.step.name} call ${t.attempts}');
          check(
            t.step == Step.WRITE || t.partial.isEmpty,
            'unverified output exposed',
          );
        }
        return t.row.id == taskId &&
            t.row.stage == Stage.REVIEW &&
            t.drafts.length == version;
      }, 'three roles delivered v$version'),
    );
    final d = task.drafts.last;
    check(
      task.attempts == version * 4 &&
          task.step == Step.IDLE &&
          task.turns.isEmpty &&
          d.turns.length == 3 &&
          d.turns[0].step == Step.COLLECT &&
          d.turns[1].step == Step.QUESTION &&
          d.turns[2].step == Step.ANSWER &&
          d.turns.every((t) => t.outputTokens > 0 && t.inputTokens > 0),
      'incorrect team steps or usage',
    );
    final citations = d.turns.first.citations;
    check(citations.isNotEmpty && citations.length <= 8, 'empty evidence');
    for (final c in citations) {
      check(
        lines[c.file - 1][c.line - 1].contains(c.quote),
        'quote does not match original',
      );
    }
    check(
      d.turns[1].text.contains(RegExp('[？?]')) && d.turns[2].text.isNotEmpty,
      'review exchange incomplete',
    );
    final text = d.text.replaceAll(RegExp(r'\s'), '');
    log(
      '${citations.length} quotes · ${d.turns[1].text} · ${d.turns[2].text}\n${d.text}',
    );
    check(
      [
            'ASTER-7481',
            '周四',
            '周五',
            '下周二',
            '回滚演练',
            '冷启动',
            '3秒',
            '2秒',
          ].every(text.contains) &&
          text.indexOf('周四') < text.indexOf('周五') &&
          text.indexOf('3秒') < text.indexOf('2秒') &&
          text.contains('风险') &&
          (text.indexOf('风险') < text.indexOf('冷启动')) == (version == 2),
      'team report v$version missed a source fact or the requested order',
    );
    final replay = selected(await ok(socket, approval));
    check(
      replay.attempts == 4 * version && replay.drafts.length == version,
      'duplicate grant triggered more work',
    );
    if (version == 1) {
      task = selected(
        await ok(
          socket,
          command(
            Operation.REVISE,
            task: taskId,
            revision: task.row.revision,
            draft: 1,
            text: '第一行保留项目代号，然后先写风险和下一步，最后写本周进展，保留计划和实际时间、数据变化。',
          ),
        ),
      );
    }
  }
  final stale = await send(
    socket,
    command(
      Operation.ACCEPT,
      task: taskId,
      revision: task.row.revision,
      draft: 1,
    ),
  );
  check(stale.error.isNotEmpty, 'an older team version was accepted');
  final accepted = await ok(
    socket,
    command(
      Operation.ACCEPT,
      task: taskId,
      revision: task.row.revision,
      draft: 2,
    ),
  );
  check(
    selected(accepted).row.stage == Stage.ACCEPTED &&
        !accepted.snapshot.pendingByTeam.containsKey(team.id),
    'the accepted team is still busy',
  );
}
