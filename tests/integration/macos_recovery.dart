// IPC-only foreground client. Every command opens a fresh desktop socket,
// including both reconnects after the private Host has been replaced.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'smoke_support.dart';

Future<void> main(List<String> args) async {
  final home = Directory(args.single);
  final socket = '${home.path}/.local/share/onagents/host.sock';
  if (!Platform.isMacOS ||
      Platform.environment['HOME'] != home.path ||
      !RegExp(r'^/private/tmp/oa-recover-[a-zA-Z0-9_]+$').hasMatch(home.path) ||
      home.resolveSymbolicLinksSync() != home.path ||
      File(socket).parent.resolveSymbolicLinksSync() !=
          File(socket).parent.path ||
      FileSystemEntity.typeSync(socket, followLinks: false) !=
          FileSystemEntityType.unixDomainSock) {
    throw StateError('expected a private recovery socket');
  }
  final sync = command(Operation.SYNC);
  final events = StreamIterator(
    stdin.transform(utf8.decoder).transform(const LineSplitter()),
  );
  var target = 0;
  Future<Task> observe(Stage stage, int attempts) async {
    final end = DateTime.now().add(const Duration(minutes: 3));
    while (DateTime.now().isBefore(end)) {
      try {
        final view = await send(socket, sync);
        check(view.error.isEmpty, 'SYNC failed');
        if (view.snapshot.hasSelected()) {
          final task = selected(view);
          check(task.row.id == target, 'task identity changed');
          if (task.row.stage == stage) {
            check(task.attempts == attempts, 'attempt counter mismatch');
            check(task.partial.isEmpty, 'partial survived interruption');
            if (stage == Stage.INTERRUPTED) {
              check(
                task.error.isNotEmpty && task.drafts.isEmpty,
                'missing incident or fabricated draft',
              );
              log(
                'incident ${task.error.contains("中断") ? "interrupted" : "worker failed"}',
              );
            }
            log(
              'task=$target state=${stage.name} attempts=${task.attempts} revision=${task.row.revision} drafts=${task.drafts.length}',
            );
            return task;
          }
          if (task.row.stage != Stage.RUNNING &&
              task.row.stage != Stage.WAITING) {
            throw StateError(
              'unexpected state ${task.row.stage.name} (attempts=${task.attempts})',
            );
          }
        }
      } on HarnessUnavailable {
        // A replacement has not bound its socket yet.
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    throw TimeoutException(stage.name);
  }

  Future<void> waitStage(String name) async {
    stdout.writeln('STEP $name');
    check(
      await events.moveNext().timeout(const Duration(seconds: 100)) &&
          events.current == name,
      'wrong barrier',
    );
  }

  try {
    final ready = await waitFor(socket, (r) => r.hasSnapshot(), 'initial Host');
    check(
      ready.snapshot.history.isEmpty && !ready.snapshot.taskRecipient.external,
      'private local session required',
    );
    await ok(
      socket,
      command(
        Operation.SAVE_MEMBER,
        member: Member(name: '本机联测', instructions: '完成一次真实、简明的中文整理。'),
      ),
    );
    final file = File('${home.path}/fixture.txt');
    await file.writeAsString('周一完成验收记录。周二核对测试进度。下周三检查恢复状态。');
    final created = selected(
      await ok(
        socket,
        command(
          Operation.START,
          text: '按时间顺序写出这三件事情，每件事各写一句。',
          paths: [file.path],
        ),
      ),
    );
    target = created.row.id;
    check(
      created.row.stage == Stage.WAITING && target > 0,
      'fresh task must wait for approval',
    );
    Future<void> allow(Task task) async {
      check(
        task.row.stage == Stage.WAITING && task.row.id == target,
        'wrong approval',
      );
      await ok(
        socket,
        command(Operation.APPROVE, task: target, revision: task.row.revision),
      );
    }

    Future<Task> retry(Task task) async {
      final next = selected(
        await ok(
          socket,
          command(Operation.RETRY, task: target, revision: task.row.revision),
        ),
      );
      check(
        next.row.stage == Stage.WAITING && next.attempts == task.attempts,
        'grant reused on retry',
      );
      return next;
    }

    await allow(created);
    await waitStage('kill-worker');
    final interrupted = await observe(Stage.INTERRUPTED, 1);
    await waitStage('same-host');
    await allow(await retry(interrupted));
    await waitStage('restart-host');
    final restored = await observe(Stage.INTERRUPTED, 2);
    await allow(await retry(restored));
    final done = await observe(Stage.REVIEW, 3);
    check(done.drafts.single.text.trim().isNotEmpty, 'no final draft');
    await ok(
      socket,
      command(
        Operation.ACCEPT,
        task: target,
        revision: done.row.revision,
        draft: done.drafts.single.version,
      ),
    );
    await observe(Stage.ACCEPTED, 3);
    await ok(socket, command(Operation.STOP_HOST));
    await waitStage('restart-clean');
    final stable = await observe(Stage.ACCEPTED, 3);
    check(
      stable.drafts.single.text == done.drafts.single.text &&
          stable.row.id == target,
      'history changed on restart',
    );
    final reread = await send(socket, sync);
    check(
      reread.snapshot.history.length == 1 &&
          reread.snapshot.history.single.id == target,
      'duplicate history row',
    );
    await ok(socket, command(Operation.STOP_HOST));
    log(
      'PASS  correct task identity, two recorded interruptions, one recovered accepted draft',
    );
  } finally {
    await events.cancel();
  }
}
