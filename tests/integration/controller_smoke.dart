// Run via tool/check_controller.sh. The HTTP client, foreground adapter,
// binary framing, SQLite journals, signing and relay encryption are real.
// --one-desktop tests two members on a single execution Host. Auth is
// synthetic. The coordinator, database and model can be the real local stack.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/account_link.dart';
import 'package:onagents_platform/native.dart';

import 'account_smoke.dart' show save, until;
import 'smoke_support.dart' show check, log;
import 'settings_smoke.dart';
import 'inspection_smoke.dart';

part 'phone_desktop_smoke.dart';

class _Port extends AccountTransport {
  _Port(this.process)
    : stream = StreamIterator(process.stdout.map(Uint8List.fromList));
  final Process process;
  final StreamIterator<Uint8List> stream;
  Future<void> tail = Future.value();
  Uint8List rest = Uint8List(0);
  int received = 0;
  int interruptions = 0;

  Future<Uint8List> _read(int count) async {
    final result = Uint8List(count);
    int pos = 0;
    while (pos < count) {
      if (rest.isEmpty) {
        check(
          await stream.moveNext().timeout(const Duration(seconds: 10)),
          'native adapter stopped',
        );
        rest = stream.current;
      }
      final take = rest.length.clamp(0, count - pos);
      result.setRange(pos, pos + take, rest);
      rest = Uint8List.sublistView(rest, take);
      pos += take;
    }
    return result;
  }

  @override
  Future<Uint8List> exchange(Uint8List body) {
    final result = tail.then((_) async {
      process.stdin.add(
        (ByteData(4)..setUint32(0, body.length)).buffer.asUint8List(),
      );
      process.stdin.add(body);
      await process.stdin.flush();
      final length = ByteData.sublistView(await _read(4)).getUint32(0);
      check(length <= maxReplyBytes, 'invalid length');
      final data = await _read(length);
      if (body.isNotEmpty && Command.fromBuffer(body).hasAccountLink()) {
        final res = Reply.fromBuffer(data);
        if (res.error.isNotEmpty) {
          log(
            'controller rejected ${Command.fromBuffer(body).accountLink.action.name}: ${res.error}',
          );
        } else if (Command.fromBuffer(body).accountLink.action ==
            LinkAction.LINK_LIVE) {
          received++;
        } else if (Command.fromBuffer(body).accountLink.action ==
                LinkAction.LINK_DIRECTORY_PAUSED ||
            Command.fromBuffer(body).accountLink.action ==
                LinkAction.LINK_RESET_LIVE) {
          interruptions++;
        }
      }
      return data;
    });
    tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  @override
  Future<void> start() => throw UnsupportedError('already launched');

  Future<void> sync() async {
    final view = (await request(Command(version: 3))).snapshot;
    check(
      view.capabilities.accountLink && !view.capabilities.inference,
      'missing control-only mode',
    );
  }

  Future<void> suspend() async {
    pauseSync();
    await exchange(Uint8List(0));
  }

  Future<void> dispose() async {
    await unbindAccount();
    await tail;
    await process.stdin.close();
    await stream.cancel();
    check(
      await process.exitCode.timeout(const Duration(seconds: 5)) == 0,
      'native adapter failed',
    );
  }
}

String _groupGoalShape(ConversationView view) => jsonEncode({
  'objective': view.goal.objective,
  'state': view.goal.state.value,
  'current': view.goal.current,
  'steps': view.goal.steps
      .map(
        (step) => [
          step.name,
          step.role.value,
          step.assignment,
          step.attempts,
          step.resultSeq,
          step.pendingSeq,
          step.dispatches
              .map((dispatch) => [dispatch.state.value, dispatch.sequence])
              .toList(),
        ],
      )
      .toList(),
  'editions': view.goal.editions
      .map((edition) => [edition.request, edition.body])
      .toList(),
});

Future<void> _exerciseMobileRevisionCap(
  ConversationClient client,
  ConversationClient a,
  ConversationClient b,
  String lead,
  String editor,
  Future<dynamic> Function(Map<String, dynamic>) control,
) async {
  const thread = 'group/mobile-revision-cap';
  await client.request(
    ConversationCommand(
      action: ConversationAction.SAVE_GROUP,
      thread: thread,
      group: ChatGroup(
        id: 'mobile-revision-cap',
        name: '版本验收联测',
        agentIds: [lead, editor],
        lead: lead,
      ),
    ),
  );
  final callsA = await control({'action': 'inferences', 'host': 'A'}) as int;
  final callsB = await control({'action': 'inferences', 'host': 'B'}) as int;
  final goalId = client.newId();
  final started = await client.request(
    ConversationCommand(
      action: ConversationAction.START_GOAL,
      thread: thread,
      text: '比较多台设备提交的六版成果',
    ),
    id: goalId,
  );
  check(started.goal.id == goalId, 'revision-cap goal did not start');

  Future<ConversationView> snapshot(
    ConversationClient peer, {
    required int editions,
    required int messages,
    bool accepted = false,
  }) async {
    final role = identical(peer, client)
        ? 'mobile'
        : identical(peer, a)
        ? 'A'
        : 'B';
    try {
      return await until<
        ConversationView
      >('revision cap $editions on $role', () async {
        if (!(await peer.read(
          '',
        )).groups.any((g) => g.id == 'mobile-revision-cap')) {
          return null;
        }
        final view = await peer.read(thread, visibleThrough: 0);
        if (view.goal.id == goalId &&
            view.goal.state == GoalState.GOAL_FAILED) {
          throw StateError(
            'revision-cap goal failed on $role at step ${view.goal.current}, rows=${view.messages.length}',
          );
        }
        if (view.goal.id != goalId ||
            view.goal.state != GoalState.GOAL_SUCCEEDED ||
            view.goal.editions.length != editions ||
            view.messages.length != messages ||
            view.pending != 0 ||
            view.messages.any((m) => m.state == ChatState.PUBLISHING) ||
            view.goal.accepted != accepted) {
          return null;
        }
        return view;
      }, seconds: 35);
    } on TimeoutException {
      final groups = (await peer.read('')).groups.length;
      final view = await peer.read(thread, visibleThrough: 0);
      throw StateError(
        'revision-cap timeout on $role: groups=$groups state=${view.goal.state} '
        'step=${view.goal.current} editions=${view.goal.editions.length} '
        'rows=${view.messages.length} pending=${view.pending}',
      );
    }
  }

  await Future.wait([
    snapshot(client, editions: 1, messages: 4),
    snapshot(a, editions: 1, messages: 4),
    snapshot(b, editions: 1, messages: 4),
  ]);
  check(
    await control({'action': 'inferences', 'host': 'A'}) == callsA + 2 &&
        await control({'action': 'inferences', 'host': 'B'}) == callsB + 1,
    'initial revision-cap goal did not execute once across A and B',
  );
  final revisionSubmitters = <String>{};
  log(
    'PASS  mobile started a goal that completed once across A and B with one edition',
  );

  for (var version = 1; version < 6; version++) {
    final request = '第 ${version + 1} 版补充要求';
    final command = ConversationCommand(
      action: ConversationAction.REVISE_GOAL,
      thread: thread,
      goalId: goalId,
      goalVersion: version,
      text: request,
    );
    final submitter = switch (version % 3) {
      1 => b,
      2 => a,
      _ => client,
    };
    final submitterName = identical(submitter, a)
        ? 'A'
        : identical(submitter, b)
        ? 'B'
        : 'mobile';
    revisionSubmitters.add(submitterName);
    final requestId = submitter.newId();
    final before = await control({'action': 'inferences', 'host': 'A'}) as int;
    await submitter.request(command, id: requestId);
    await submitter.request(command, id: requestId);
    final edition = version + 1;
    final rows = 4 + version * 2;
    final views = await Future.wait([
      snapshot(client, editions: edition, messages: rows),
      snapshot(a, editions: edition, messages: rows),
      snapshot(b, editions: edition, messages: rows),
    ]);
    check(
      views.every(
            (view) =>
                view.goal.editions.last.request == request &&
                view.goal.editions.last.body == view.messages.last.text &&
                _groupGoalShape(view) == _groupGoalShape(views.first),
          ) &&
          await control({'action': 'inferences', 'host': 'A'}) == before + 1,
      'revision $edition duplicated or diverged across phone, A and B',
    );
    log(
      'PASS  $submitterName submitted revision $edition; target and all editions/steps match',
    );
  }
  check(
    revisionSubmitters.containsAll({'A', 'B', 'mobile'}),
    'not every authorized participant submitted a revision',
  );
  final beforeRejected =
      await control({'action': 'inferences', 'host': 'A'}) as int;
  final latest = await snapshot(client, editions: 6, messages: 14);
  Future<bool> rejected(int version, String request) async {
    try {
      await client.request(
        ConversationCommand(
          action: ConversationAction.REVISE_GOAL,
          thread: thread,
          goalId: goalId,
          goalVersion: version,
          text: request,
        ),
      );
      return false;
    } on ChatFailure {
      return true;
    }
  }

  check(
    await rejected(5, '过期版次') &&
        await rejected(6, '第七版不应创建') &&
        await control({'action': 'inferences', 'host': 'A'}) == beforeRejected,
    'stale or seventh revision was accepted or started model work',
  );
  for (final device in [client, a, b]) {
    final unchanged = await snapshot(device, editions: 6, messages: 14);
    check(
      unchanged.goal.editions.last.body == latest.goal.editions.last.body &&
          unchanged.messages.length == latest.messages.length,
      'rejected revision changed a replica',
    );
  }
  final accept = ConversationCommand(
    action: ConversationAction.ACCEPT_GOAL,
    thread: thread,
    goalId: goalId,
    goalVersion: 6,
  );
  final acceptId = client.newId();
  await client.request(accept, id: acceptId);
  await client.request(accept, id: acceptId);
  for (final device in [client, a, b]) {
    final accepted = await snapshot(
      device,
      editions: 6,
      messages: 15,
      accepted: true,
    );
    check(
      accepted.messages.where((m) => m.text == '已验收第 6 版成果').length == 1,
      'sixth-edition acceptance was not unique on every replica',
    );
  }
  check(
    await control({'action': 'inferences', 'host': 'A'}) == beforeRejected,
    'acceptance triggered model inference',
  );
  log(
    'PASS  B, A, mobile, B and A submitted revisions 2–6 in order. '
    'Stale and seventh versions were rejected. '
    'One sixth-edition acceptance reached all replicas.',
  );
}

Future<void> main(List<String> args) async {
  final resumeOnly = args.length == 3 && args[1] == '--resume-only';
  final single = resumeOnly || args.length == 3 && args[1] == '--one-desktop';
  final revisionOnly = args.length == 3 && args[1] == '--revision-only';
  if (!single && !revisionOnly && args.length != 2) {
    throw ArgumentError(
      'usage: controller_smoke.dart HOST [--one-desktop|--revision-only] ABI',
    );
  }
  final dir = await Directory.systemTemp.createTemp('oa-device-');
  final process = await Process.start(
    'python3',
    ['-B', 'account_cluster.py', File(args.first).absolute.path],
    environment: {
      'ONAGENTS_TEST_SINGLE_DESKTOP': single ? '1' : '0',
      'ONAGENTS_TEST_GROUP_MEMBERS': revisionOnly ? '1' : '0',
    },
  );
  final port = _Port(await Process.start(args.last, [dir.path]));
  final stderrPump = process.stderr
      .transform(utf8.decoder)
      .listen(stderr.write);
  final input = StreamIterator(
    process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
  );
  Future<dynamic> response([Map<String, dynamic>? request]) async {
    if (request != null) process.stdin.writeln(jsonEncode(request));
    check(
      await input.moveNext().timeout(const Duration(seconds: 35)),
      'fixture stopped',
    );
    return jsonDecode(input.current);
  }

  Future<ConversationClient> login({bool other = false}) async {
    final path =
        await response({'action': 'controller', 'other': other}) as String;
    final profile = jsonDecode(await File(path).readAsString()) as Map;
    final user = profile['user_id'] as String;
    port.bindAccount(
      owner: user,
      url: profile['supabase_url'] as String,
      publishable: profile['anon_key'] as String,
      access: () => profile['access_token'] as String,
    );
    await port.sync();
    return ConversationClient(port, user);
  }

  try {
    final config = await response() as Map;
    final sockets = (config['sockets'] as Map).cast<String, String>();
    final owners = (config['owners'] as Map).cast<String, String>();
    ConversationClient desktop(String n) =>
        ConversationClient(NativeTransport('', sockets[n]!), owners[n]!);
    if (resumeOnly) {
      await _exercisePhoneResume(await login(), desktop('B'), response);
      return;
    }
    if (single) {
      await _exercisePhoneDesktop(await login(), desktop('B'), port, response);
      return;
    }
    final a = desktop('A'), b = desktop('B');
    await response({'action': 'configure', 'host': 'A'});
    await save(a, '主编');
    await save(b, '审阅');
    final client = await login();
    Future<AccountDirectory> directory(ConversationClient c, int count) =>
        until<AccountDirectory>(
          'controller account directory ($count peers)',
          () async {
            final d = (await c.read('')).accountDirectory;
            return d.ready &&
                    d.devices.length == count &&
                    d.devices.every((v) => v.online && v.agents.length == 1)
                ? d
                : null;
          },
        );
    final roster = await directory(client, 2);
    String route(String name) =>
        'remote/${roster.devices.expand((d) => d.agents).singleWhere((p) => p.name == name).id}';
    final lead = route('主编'), editor = route('审阅');
    await until<bool>(
      'controller shown as a device, without invented Agents',
      () async {
        final d = (await a.read('')).accountDirectory;
        return d.devices.any(
              (x) =>
                  x.id == roster.localDeviceId && x.online && x.agents.isEmpty,
            )
            ? true
            : null;
      },
    );
    if (revisionOnly) {
      await _exerciseMobileRevisionCap(
        client,
        a,
        b,
        lead,
        editor,
        (request) => response(request),
      );
      return;
    }
    log(
      'PASS  native foreground controller sees both desktop Agents, no fake profile is advertised',
    );
    await until<bool>('activity across native account bridge', () async {
      final dir = (await client.read('')).accountDirectory;
      return dir.ready &&
              dir.devices.length == 2 &&
              dir.devices.every(
                (d) => d.online && d.activity == DeviceActivity.ACTIVITY_IDLE,
              )
          ? true
          : null;
    });
    log(
      'PASS  mobile controller receives fresh activity from both executing Hosts',
    );
    await client.read(editor);
    await response({
      'action': 'interrupt_next_receipt',
      'sender': roster.localDeviceId,
    });
    await response({'action': 'hold'});
    final pauses = port.interruptions;
    try {
      await client.send(editor, '检查这个测试句子。', id: client.newId());
      await until<bool>(
        'retry the same envelope after a lost receipt',
        () async {
          if (await response({'action': 'delivery_recovered'}) != true) {
            return null;
          }
          check(
            port.interruptions > pauses,
            'lost socket left the old account route active',
          );
          final state = await client.read(editor);
          check(
            state.accountDirectory.ready &&
                state.accountDirectory.localDeviceId == roster.localDeviceId,
            'retry before rechecking identity',
          );
          return true;
        },
        seconds: 35,
      );
    } finally {
      await response({'action': 'release'});
    }
    await until<bool>('remote reply', () async {
      final view = await client.read(editor);
      if (view.pending != 0) return null;
      check(
        view.messages.length == 2 && view.messages.last.text == 'B · 第 1 次回复',
        'wrong private reply',
      );
      return true;
    }, seconds: 80);
    log('PASS  encrypted turn from the mobile ABI executed on Host B');
    check(
      await response({'action': 'inferences'}) == 1,
      'network recovery duplicated inference',
    );
    log(
      'PASS  lost receipt recovered after directory refresh with original envelope, one model call',
    );
    await exerciseSettings(client, b, editor, race: false);
    await exerciseInspection(client, b, running: false);
    await client.draft(editor, '未发送的草稿');
    await response({'action': 'directory_offline', 'offline': true});
    try {
      await until<bool>('foreground directory paused', () async {
        final view = await client.read(editor);
        final dir = view.accountDirectory;
        if (!dir.syncPaused) return null;
        check(
          !dir.ready &&
              dir.devices.length == 2 &&
              dir.devices.every(
                (d) => !d.online && d.agents.length == 1 && d.lastSeenAt > 0,
              ),
          'stale peers still online or hidden',
        );
        check(
          view.draft == '未发送的草稿' && view.messages.length == 2,
          'local data lost',
        );
        return true;
      });
      var blocked = false;
      try {
        await client.send(editor, '未发送的草稿', id: client.newId());
      } on ChatFailure {
        blocked = true;
      }
      check(blocked, 'offline controller accepted a send');
    } finally {
      await response({'action': 'directory_offline', 'offline': false});
    }
    final online = await directory(client, 2);
    check(
      online.localDeviceId == roster.localDeviceId &&
          (await client.read(editor)).draft == '未发送的草稿' &&
          await response({'action': 'inferences', 'host': 'B'}) == 1,
      'account directory reconnected as a new device or auto-sent draft',
    );
    log(
      'PASS  native controller pauses stale routes, keeps history and draft, recovers without auto-send',
    );
    await port.suspend();
    var refused = false;
    try {
      await client.read(editor);
    } on HarnessInactive {
      refused = true;
    }
    check(refused, 'access during pause');
    port.resumeSync();
    await port.sync();
    final after = await directory(client, 2);
    check(
      after.localDeviceId == roster.localDeviceId,
      'resume replaced identity',
    );
    final restored = await client.read(editor);
    check(
      restored.draft == '未发送的草稿' && restored.messages.length == 2,
      'draft or transcript lost',
    );
    log(
      'PASS  leaving and re-entering the ABI preserves identity, draft and chat',
    );

    const thread = 'group/foreground';
    await client.request(
      ConversationCommand(
        action: ConversationAction.SAVE_GROUP,
        thread: thread,
        group: ChatGroup(
          id: 'foreground',
          name: '跨端协作',
          agentIds: [lead, editor],
          lead: lead,
        ),
      ),
    );
    await client.send(thread, '两台设备一起处理。', target: editor, id: client.newId());
    Future<ConversationView> complete(
      ConversationClient c,
      int rows, {
      bool goal = false,
      bool accepted = false,
    }) => until<ConversationView>('group of $rows messages', () async {
      if (!(await c.read('')).groups.any((g) => g.id == 'foreground')) {
        return null;
      }
      final v = await c.read(thread, visibleThrough: 0);
      if (v.pending != 0 ||
          v.messages.length < rows ||
          v.messages.any((m) => m.state == ChatState.PUBLISHING) ||
          (accepted && !v.goal.accepted) ||
          (goal && v.goal.state != GoalState.GOAL_SUCCEEDED)) {
        return null;
      }
      check(
        v.messages.length == rows &&
            v.messages.every((m) => m.state == ChatState.POSTED),
        'inconsistent transcript',
      );
      return v;
    }, seconds: 115);
    final posted = await complete(client, 2);
    check(posted.messages.last.text == 'B · 第 2 次回复', 'incorrect mention');
    final onA = await complete(a, 2);
    final onB = await complete(b, 2);
    check(
      posted.unread[thread] == 1 &&
          onA.unread[thread] == 2 &&
          onB.unread[thread] == 2,
      'expected independent unread counts before reading',
    );
    log(
      'PASS  controller created an all-remote group and mentioned B, both Hosts saw the transcript',
    );
    // Preview and open an original on each local journal. A group row can
    // have a different local sequence and author alias on each participant.
    final bDevice = roster.devices
        .singleWhere((d) => d.agents.any((p) => 'remote/${p.id}' == editor))
        .id;
    final groupQuery = ChatSearch(
      text: '第 2 次回复',
      thread: thread,
      author: editor,
      deviceId: bDevice,
    );
    for (final peer in [client, a, b]) {
      final query = peer == b
          ? ChatSearch(text: groupQuery.text, thread: thread, deviceId: 'local')
          : groupQuery;
      final hits = await peer.search(query);
      final hit = hits.hits.single;
      final opened = await peer.search(
        query.deepCopy()..source = hit.message.sequence,
      );
      check(
        opened.hits.single.message.text == 'B · 第 2 次回复' && !hit.related,
        'search mapped the wrong speaker or thread',
      );
    }
    check(
      (await client.read('')).unread[thread] == 1 &&
          (await a.read('')).unread[thread] == 2 &&
          (await b.read('')).unread[thread] == 2,
      'search incorrectly marked the group read',
    );
    final direct = await client.search(
      ChatSearch(text: '第 1 次回复', thread: editor, deviceId: bDevice),
    );
    check(direct.hits.single.thread == editor, 'mobile direct search failed');
    log(
      'PASS  scoped group and private previews opened locally on mobile and both Hosts without marking read',
    );
    await a.read(thread, visibleThrough: onA.messages.last.sequence);
    await until<bool>('A read to controller and B', () async {
      final home = await client.read('');
      final other = await b.read('');
      return !home.unread.containsKey(thread) &&
              !other.unread.containsKey(thread)
          ? true
          : null;
    }, seconds: 100);
    log(
      'PASS  group read on A reached the mobile home and B without triggering inference',
    );
    await client.request(
      ConversationCommand(
        action: ConversationAction.START_GOAL,
        thread: thread,
        text: '核对活动安排并汇总。',
      ),
    );
    final done = await complete(client, 6, goal: true);
    check(done.goal.steps.length == 3, 'unbounded goal');
    check(done.messages.last.text.startsWith('A · '), 'wrong lead');
    final replica = await complete(b, 6, goal: true);
    check(
      replica.messages.last.text == done.messages.last.text,
      'divergent replicas',
    );
    check(port.received > 2, 'no inbox activity');
    log(
      'PASS  one goal on the controller triggered planning on A, execution on B and synthesis on A',
    );

    check(
      replica.goal.editions.single.body == done.messages.last.text,
      'guest edition must use its own local transcript',
    );
    final revise = ConversationCommand(
      action: ConversationAction.REVISE_GOAL,
      thread: thread,
      goalId: replica.goal.id,
      goalVersion: 1,
      text: '附上具体地点。',
    );
    final reviseId = b.newId();
    await b.request(revise, id: reviseId);
    await b.request(revise, id: reviseId);
    final revised = await complete(a, 8, goal: true);
    check(
      revised.goal.editions.length == 2 &&
          revised.goal.editions.last.request == '附上具体地点。' &&
          revised.goal.editions.last.body == revised.messages.last.text,
      'revision should create a single new synthesis',
    );
    final accept = ConversationCommand(
      action: ConversationAction.ACCEPT_GOAL,
      thread: thread,
      goalId: revised.goal.id,
      goalVersion: 2,
    );
    final approvalId = a.newId();
    await a.request(accept, id: approvalId);
    await a.request(accept, id: approvalId);
    for (final device in [client, a, b]) {
      final result = await complete(device, 9, goal: true, accepted: true);
      check(
        result.goal.accepted && result.messages.last.text == '已验收第 2 版成果',
        'replica missed the unique acceptance',
      );
    }
    log(
      'PASS  B requested a revision, A accepted once and the mobile home retained both editions',
    );

    await _exerciseMobileRevisionCap(
      client,
      a,
      b,
      lead,
      editor,
      (request) => response(request),
    );

    await port.unbindAccount();
    final outsider = await login(other: true);
    final third = await until<ConversationView>('different account', () async {
      final v = await outsider.read('');
      return v.accountDirectory.ready ? v : null;
    });
    check(
      third.groups.isEmpty &&
          third.accountDirectory.devices.every(
            (d) => d.agents.every((p) => p.name != '主编' && p.name != '审阅'),
          ),
      'leaked shared account',
    );
    refused = false;
    try {
      await client.read(thread);
    } on HarnessInactive {
      refused = true;
    }
    check(refused, 'stale command accepted');
    check(
      (await outsider.search(groupQuery)).hits.isEmpty,
      'another account searched group history',
    );
    refused = false;
    try {
      await client.search(groupQuery);
    } on HarnessInactive {
      refused = true;
    }
    check(refused, 'stale search crossed the mobile foreground lease');
    final again = await login();
    check(
      (await directory(again, 2)).localDeviceId == roster.localDeviceId,
      're-login changed identity',
    );
    check(
      (await again.read(editor)).messages.length == 2,
      'history lost or replayed',
    );
    log(
      'PASS  switching accounts rejects old conversations and restores the correct workspace',
    );
    await a.request(
      ConversationCommand(
        action: ConversationAction.SAVE_AGENT,
        thread: 'agent/office',
        agent: ChatAgent(
          id: 'office',
          role: '统筹',
          style: 'auto',
          member: Member(name: '场地协调', avatar: 2, instructions: '核实活动场地。'),
        ),
      ),
    );
    final coordinator = await until<String>(
      'second local contributor',
      () async {
        final d = (await again.read('')).accountDirectory;
        final p = d.devices
            .expand((d) => d.agents)
            .where((p) => p.name == '场地协调')
            .firstOrNull;
        return d.ready && p != null ? 'remote/${p.id}' : null;
      },
    );
    const parallelThread = 'group/parallel';
    await again.request(
      ConversationCommand(
        action: ConversationAction.SAVE_GROUP,
        thread: parallelThread,
        group: ChatGroup(
          id: 'parallel',
          name: '并行联测',
          agentIds: [lead, editor, coordinator],
          lead: lead,
        ),
      ),
    );
    Future<int> calls() async {
      final first =
          await response({'action': 'inferences', 'host': 'A'}) as int;
      return first +
          (await response({'action': 'inferences', 'host': 'B'}) as int);
    }

    final baseline = await calls();
    final parallelId = again.newId();
    final task = ConversationCommand(
      action: ConversationAction.START_GOAL,
      thread: parallelThread,
      text: '并发验收清单',
      allowConsult: true,
    );
    await again.request(task, id: parallelId);
    await again.request(task, id: parallelId);
    for (final device in [again, a, b]) {
      final result = await until<ConversationView>(
        'parallel handoff on all three clients',
        () async {
          if (!(await device.read('')).groups.any((g) => g.id == 'parallel')) {
            return null;
          }
          final v = await device.read(parallelThread, visibleThrough: 0);
          if (!v.hasGoal()) return null;
          check(
            v.goal.state != GoalState.GOAL_FAILED,
            'parallel step failed: ${v.goal.error}',
          );
          return v.goal.state == GoalState.GOAL_SUCCEEDED ? v : null;
        },
        seconds: 210,
      );
      check(
        result.goal.hasConsultation() &&
            result.goal.consultation.answerSeq > 0 &&
            result.goal.consultation.asker == 1 &&
            result.messages.length == 7 &&
            result.messages.last.text == '两项就绪' &&
            result.goal.steps[1].attempts == 3 &&
            result.goal.steps[2].attempts == 1,
        'wrong overlap, missing answer, or duplicate work: ${result.messages.map((m) => m.text)}',
      );
    }
    check(await calls() == baseline + 6, 'overcharged model requests');
    log(
      'PASS  two execution Hosts overlapped, one directed consultation was correlated, six calls including synthesis',
    );

    // Retire an in-flight remote request before its delayed model response.
    // Consent and generation are both checked on the mobile home.
    const resumeObjective = '暂停后继续核实情况';
    final beforePause = await calls();
    final previous = (await again.read(thread)).goal.id;
    await response({'action': 'hold'});
    late ChatGoal paused;
    try {
      await again.request(
        ConversationCommand(
          action: ConversationAction.START_GOAL,
          thread: thread,
          text: resumeObjective,
        ),
      );
      final initial = await until<ChatGoal>('in-flight leader', () async {
        final goal = (await again.read(thread)).goal;
        return goal.id != previous &&
                goal.steps.first.pendingSeq != 0 &&
                await calls() == beforePause + 1
            ? goal
            : null;
      });
      final freeze = ConversationCommand(
        action: ConversationAction.ADJUST_GOAL,
        thread: thread,
        goalId: initial.id,
        adjustment: GoalAdjustment(generation: initial.generation),
      );
      final pauseId = again.newId();
      await again.request(freeze, id: pauseId);
      await again.request(freeze, id: pauseId);
      paused = (await again.read(thread)).goal;
      check(
        paused.paused &&
            paused.generation > initial.generation &&
            paused.steps.every((s) => s.pendingSeq == 0),
        'pending reservation survived pause',
      );
      for (final peer in [a, b]) {
        await until<bool>('pause visible to both workers', () async {
          final g = (await peer.read(thread, visibleThrough: 0)).goal;
          return g.id == paused.id && g.paused ? true : null;
        });
      }
    } finally {
      await response({'action': 'release'});
    }
    final resume = ConversationCommand(
      action: ConversationAction.ADJUST_GOAL,
      thread: thread,
      goalId: paused.id,
      adjustment: GoalAdjustment(generation: paused.generation, resume: true),
    );
    var denied = false;
    try {
      await again.request(resume);
    } on ChatFailure {
      denied = true;
    }
    check(
      denied &&
          (await again.read(thread)).goal.paused &&
          await calls() == beforePause + 1,
      'resume without consent',
    );
    resume.adjustment.confirmCost = true;
    final resumeId = again.newId();
    await again.request(resume, id: resumeId);
    await again.request(resume, id: resumeId);
    for (final device in [again, a, b]) {
      final resumed = await until<ChatGoal>('resumed once', () async {
        final g = (await device.read(thread, visibleThrough: 0)).goal;
        check(g.state != GoalState.GOAL_FAILED, 'resume failed ${g.error}');
        return g.id == paused.id && g.state == GoalState.GOAL_SUCCEEDED
            ? g
            : null;
      }, seconds: 120);
      check(
        resumed.resumes == 1 &&
            resumed.steps.first.attempts == 2 &&
            resumed.steps.first.dispatches.first.state ==
                DispatchState.DISPATCH_RETIRED &&
            resumed.steps.first.dispatches.last.state ==
                DispatchState.DISPATCH_RETURNED &&
            resumed.steps.last.attempts == 1 &&
            resumed.editions.length == 1,
        'late answer or duplicate resumed work',
      );
    }
    check(await calls() == beforePause + 4, 'extra model calls after pause');
    log(
      'PASS  pause on mobile home, consent enforced, late answer fenced and three steps resumed exactly once',
    );

    final lastRun = (await again.read(thread)).goal;
    await again.request(
      ConversationCommand(
        action: ConversationAction.ACCEPT_GOAL,
        thread: thread,
        goalId: lastRun.id,
        goalVersion: lastRun.editions.length,
      ),
    );
    final phoneId = roster.localDeviceId;
    final desktopId = (await a.read('')).accountDirectory.localDeviceId;
    final currentGroup = (await again.read(
      thread,
    )).groups.singleWhere((g) => 'group/${g.id}' == thread);
    final transfer = ConversationCommand(
      action: ConversationAction.TRANSFER_GROUP,
      thread: thread,
      target: desktopId,
      groupRevision: currentGroup.revision,
    );
    final transferId = again.newId();
    await until<bool>('all delivery ACKs before handoff', () async {
      try {
        await again.request(transfer, id: transferId);
      } on ChatFailure catch (e) {
        if (!e.message.contains('收齐消息')) rethrow;
        return null;
      }
      return true;
    }, seconds: 80);
    await again.request(transfer, id: transferId);
    for (final device in [again, a, b]) {
      await until<bool>('one new authority everywhere', () async {
        final v = await device.read(thread, visibleThrough: 0);
        if (v.hasTransfer()) {
          check(!v.transfer.expired, 'handoff expired');
          return null;
        }
        final g = v.groups.singleWhere((g) => 'group/${g.id}' == thread);
        if (g.homeDeviceId != desktopId) return null;
        check(
          g.revision == currentGroup.revision + 1 &&
              g.controllers.contains(phoneId) &&
              v.goal.accepted &&
              v.goal.editions.last.body == lastRun.editions.last.body,
          'transfer changed history, lost the phone or moved twice',
        );
        return true;
      }, seconds: 130);
    }
    var staleDenied = false;
    try {
      await again.request(transfer);
    } on ChatFailure {
      staleDenied = true;
    }
    check(staleDenied, 'former owner transferred twice');
    final afterMove = await calls();
    await again.request(
      ConversationCommand(
        action: ConversationAction.START_GOAL,
        thread: thread,
        text: '转交调度后的检查',
      ),
    );
    for (final device in [a, b, again]) {
      await until<bool>('new desktop scheduled the phone goal', () async {
        final v = await device.read(thread, visibleThrough: 0);
        if (!v.hasGoal() || v.goal.id == lastRun.id) return null;
        check(
          v.goal.state != GoalState.GOAL_FAILED,
          'new owner could not schedule',
        );
        return v.goal.state == GoalState.GOAL_SUCCEEDED &&
                v.goal.steps.every((s) => s.attempts == 1) &&
                v.goal.editions.single.body.isNotEmpty
            ? true
            : null;
      }, seconds: 160);
    }
    check(await calls() == afterMove + 3, 'second writer after handoff');
    log(
      'PASS  mobile released ordering to A, the old home remained a controller, next goal ran once on A and B',
    );

    final audit = await response({'action': 'account_audit'}) as Map;
    final observed = (audit['observed'] as List).cast<String>().toSet();
    check(
      observed.containsAll({'device', 'sealed live frame'}) &&
          audit['rows'] == 0 &&
          (audit['violations'] as List).isEmpty,
      'unexpected foreground account data: $audit',
    );
    log(
      'PASS  foreground account requests exclude draft, credential, prompt and message markers',
    );
  } finally {
    await port.dispose();
    await process.stdin.close();
    await input.cancel();
    final code = await process.exitCode.timeout(const Duration(seconds: 20));
    await stderrPump.cancel();
    await dir.delete(recursive: true);
    check(code == 0, 'fixture failure');
  }
}
