// Two separate local desktop Hosts exercise SQLite, the local IPC, the
// TypeScript coordinator and the actual PostgreSQL permissions. All accounts
// and model replies come from disposable fixtures, even on a signed-in PC.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

import 'account_smoke.dart' show until;
import 'smoke_support.dart';

Future<void> main(List<String> args) async {
  final fx = await Process.start(
    'python3',
    ['-B', 'account_cluster.py', File(args.single).absolute.path],
    environment: {
      'ONAGENTS_TEST_POSTGREST': '1',
      'ONAGENTS_TEST_SINGLE_DESKTOP': '0',
      'ONAGENTS_TEST_GGUF': '',
      'ONAGENTS_TEST_PEER_HOST': File(args.single).absolute.path,
    },
  );
  final errors = fx.stderr.transform(utf8.decoder).listen(stderr.write);
  final lines = StreamIterator(
    fx.stdout.transform(utf8.decoder).transform(const LineSplitter()),
  );
  Future<dynamic> control([String? action]) async {
    if (action != null) {
      fx.stdin.writeln(jsonEncode({'action': action, 'host': 'B'}));
    }
    check(
      await lines.moveNext().timeout(const Duration(seconds: 45)),
      'fixture stopped',
    );
    return jsonDecode(lines.current);
  }

  try {
    final config = await control() as Map;
    String socket(String name) => config['sockets'][name] as String;
    ConversationClient client(String name) => ConversationClient(
      NativeTransport('', socket(name)),
      config['owners'][name] as String,
    );
    UnixSyncRpcClient sync(String name) => UnixSyncRpcClient(
      socketPath: socket(name).replaceFirst('host.sock', 'sync.sock'),
    );
    final a = client('A'), b = client('B'), c = client('C');
    final mirror = sync('A');
    final source = sync('B');
    Future<TaskSyncPolicy> policy(ConversationClient chat) async {
      final view = await chat.read('');
      check(view.hasTaskSync(), 'missing desktop task sync setting');
      return view.taskSync;
    }

    Future<void> toggle(ConversationClient chat, bool enabled) async {
      final shown = await policy(chat);
      final view = await chat.request(
        ConversationCommand(
          action: ConversationAction.SET_TASK_SYNC,
          taskSync: shown.deepCopy()..enabled = enabled,
          confirmTaskUpload: enabled,
        ),
      );
      check(
        view.taskSync.enabled == enabled &&
            view.taskSync.revision == shown.revision + 1,
        'task switch was not committed',
      );
    }

    Future<Task> run(String goal) async {
      final task = selected(
        await ok(socket('B'), command(Operation.START, text: goal)),
      );
      return selected(
        await waitFor(
          socket('B'),
          (reply) =>
              reply.snapshot.selected.row.id == task.row.id &&
              reply.snapshot.selected.row.stage == Stage.REVIEW,
          'draft ready',
        ),
      );
    }

    Future<void> accept(Task task) async {
      final accepted = selected(
        await ok(
          socket('B'),
          command(
            Operation.ACCEPT,
            task: task.row.id,
            revision: task.row.revision,
            draft: task.drafts.last.version,
          ),
        ),
      );
      check(accepted.row.stage == Stage.ACCEPTED, 'could not accept task');
    }

    Future<void> audit({bool sharing = false}) async {
      final report = await control('account_audit') as Map;
      final seen = (report['observed'] as List).cast<String>();
      check(
        (report['violations'] as List).isEmpty,
        'private task material appeared on the wire',
      );
      for (final name in ['session.pull', 'session.push']) {
        check(
          seen.contains(name) == sharing,
          'unexpected request category $name',
        );
      }
    }

    for (final chat in [a, b, c]) {
      check(!(await policy(chat)).enabled, 'unexpected initial consent');
    }
    await until<bool>('two registered devices', () async {
      final origin = await source.status();
      final viewer = await mirror.status();
      return origin['device_uuid'] != null && viewer['device_uuid'] != null
          ? true
          : null;
    });
    await ok(
      socket('B'),
      command(
        Operation.SAVE_MEMBER,
        member: Member(name: '编辑', instructions: '只在本机生效的任务指令，请简短回答。'),
      ),
    );
    await accept(await run('禁止上传的任务，第一项只保存在本机。'));
    await audit();
    log(
      'PASS  discover devices and finish a task with zero session uploads or downloads',
    );
    await toggle(b, true);
    await control('restart');
    check(
      (await policy(b)).enabled && !(await policy(a)).enabled,
      'permission changed after restart or leaked to another device',
    );
    const shared = '只同步这项新任务，请描述窗外的颜色。';
    final task = await run(shared);
    await until<bool>(
      'first opt-in push',
      () async =>
          ((await source.status())['session_pushes'] as int) > 0 ? true : null,
    );
    check((await mirror.listSessions()).isEmpty, 'disabled peer read a mirror');
    await toggle(a, true);
    final uid = await until<String>('one new task in mirror', () async {
      final sessions = await mirror.listSessions();
      if (sessions.isEmpty) return null;
      return sessions.single.sessionUid;
    });
    final before = await until<List<RemoteSessionEvent>>(
      'first events',
      () async {
        final rows = await mirror.listEvents(uid);
        return rows.isEmpty ? null : rows;
      },
    );
    check(
      before.every((e) => e.goal == shared && e.replyText.isEmpty),
      'a private draft was shared',
    );
    await accept(task);
    await until<bool>('accepted draft visible', () async {
      final rows = await mirror.listEvents(uid);
      return rows.any((e) => e.replyText == task.drafts.last.text)
          ? true
          : null;
    });
    await audit(sharing: true);
    log(
      'PASS  explicit opt-in on two Hosts, no old task or draft, accepted text visible',
    );
    await toggle(c, true);
    check((await sync('C').listSessions()).isEmpty, 'another user read a copy');
    await toggle(b, false);
    await accept(await run('禁止上传的任务，关闭后的第二项。'));
    await toggle(b, true);
    final finalTask = await run('允许同步的后续新任务。');
    await accept(finalTask);
    await until<bool>('no backfill', () async {
      final sessions = await mirror.listSessions();
      check(sessions.length <= 2, 'a disabled task was backfilled');
      return sessions.length == 2 ? true : null;
    });
    check((await sync('C').listSessions()).isEmpty, 'RLS leaked another owner');
    await audit(sharing: true);
    await toggle(a, false);
    check(
      (await mirror.listSessions()).isEmpty &&
          (await mirror.listEvents(uid)).isEmpty,
      'disabled mirror was still visible',
    );
    log(
      'PASS  post-opt-out tasks stay private after re-enabling and a second account sees no copies',
    );
    await toggle(b, false);

    Future<TaskCopyReview> copies(
      ConversationClient chat, {
      String? erase,
    }) async {
      final id = chat.newId();
      final reply = await chat.request(
        ConversationCommand(
          action: erase == null
              ? ConversationAction.CHECK_TASK_COPIES
              : ConversationAction.DELETE_TASK_COPIES,
          taskSync: await policy(chat),
          copyReviewId: erase,
        ),
        id: id,
      );
      check(
        reply.hasTaskCopies() && reply.taskCopies.requestId == id,
        'unmatched copy operation',
      );
      return until<TaskCopyReview>(
        'copy operation on current device',
        () async {
          final view = (await chat.read('')).taskCopies;
          check(view.requestId == id, 'copy operation changed');
          if (view.pending) return null;
          check(
            view.error.isEmpty && !view.recheckRequired,
            'copy request failed: ${view.error}',
          );
          return view;
        },
      );
    }

    Future<void> reject(ConversationClient chat, String handle) async {
      try {
        await copies(chat, erase: handle);
        throw StateError('accepted stale copy confirmation');
      } on ChatFailure {
        // A rejected command must not send an RPC.
      }
    }

    final scope = await copies(b);
    check(
      scope.sessions == 2 &&
          scope.events > 0 &&
          scope.reviewId.isNotEmpty &&
          !scope.deleted,
      'wrong origin counts',
    );
    final another = await copies(a);
    check(
      another.sessions == 0 && another.events == 0 && another.reviewId.isEmpty,
      'device scope lost',
    );
    await reject(a, scope.reviewId);
    await control('restart');
    await until<bool>(
      'registered after restart',
      () async => (await source.status())['device_uuid'] != null ? true : null,
    );
    await reject(b, scope.reviewId);
    final fresh = await copies(b);
    check(
      fresh.reviewId != scope.reviewId && fresh.sessions == scope.sessions,
      'lost scope on restart',
    );
    await reject(b, scope.reviewId);
    final erased = await copies(b, erase: fresh.reviewId);
    check(
      erased.deleted &&
          erased.sessions == fresh.sessions &&
          erased.events == fresh.events &&
          erased.reviewId.isEmpty,
      'incorrect erasure acknowledgement',
    );
    await reject(b, fresh.reviewId);
    final cleared = await copies(b);
    check(
      cleared.sessions == 0 && cleared.events == 0 && cleared.reviewId.isEmpty,
      'cloud records remain after erase',
    );
    final retained = selected(
      await ok(socket('B'), command(Operation.SYNC, task: task.row.id)),
    );
    check(
      retained.row.goal == shared && retained.row.stage == Stage.ACCEPTED,
      'local original lost',
    );
    await toggle(a, true);
    check(
      (await mirror.listEvents(uid)).isNotEmpty,
      'existing local mirror was overwritten',
    );
    log(
      'PASS  origin-only review, stale and replayed handles rejected, cloud empty, local records preserved',
    );
    await toggle(b, true);
    final newTask = await run('清理后明确同意的新任务。');
    await accept(newTask);
    await until<bool>('authorized new generation', () async {
      final sessions = await mirror.listSessions();
      if (sessions.length < 3) return null;
      check(
        sessions.length == 3 && sessions.any((s) => s.sessionUid.length == 67),
        'unexpected session identities',
      );
      return true;
    });
    await toggle(b, false);
    final next = await copies(b);
    check(
      next.sessions == 1 && next.events > 0,
      'retired content was re-uploaded',
    );
    await reject(b, fresh.reviewId);
    await audit(sharing: true);
    log(
      'PASS  fresh opt-in writes only one new task after clearing the old generation',
    );
  } finally {
    await fx.stdin.close();
    await lines.cancel();
    final exitCode = await fx.exitCode.timeout(const Duration(seconds: 25));
    await errors.cancel();
    check(exitCode == 0, 'fixture cleanup failed');
  }
}
