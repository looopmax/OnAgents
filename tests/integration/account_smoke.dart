// Run from tests/integration via dart run account_smoke.dart <onagents-host>.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

import 'goal_review_smoke.dart';
import 'workspace_queue_smoke.dart';
import 'smoke_support.dart';
import 'settings_smoke.dart';
import 'inspection_smoke.dart';

part 'offline_smoke.dart';
part 'attachment_smoke.dart';
part 'scoped_tool_smoke.dart';
part 'resume_smoke.dart';
part 'soak_smoke.dart';
part 'archive_smoke.dart';

Future<T> until<T>(
  String label,
  Future<T?> Function() attempt, {
  int seconds = 50,
}) async {
  final limit = DateTime.now().add(Duration(seconds: seconds));
  do {
    final value = await attempt();
    if (value != null) return value;
    await Future<void>.delayed(const Duration(milliseconds: 350));
  } while (DateTime.now().isBefore(limit));
  throw TimeoutException('Waiting for $label');
}

Future<ChatAgent> save(
  ConversationClient client,
  String name, {
  int revision = 0,
  int avatar = 2,
  bool? hidden,
}) async {
  // Identical local IDs on different devices must never shadow one another.
  final view = await client.request(
    ConversationCommand(
      action: ConversationAction.SAVE_AGENT,
      thread: 'agent/writer',
      agent: ChatAgent(
        id: 'writer',
        revision: revision,
        hiddenFromAccount: hidden,
        role: '编辑',
        style: 'auto',
        member: Member(name: name, avatar: avatar, instructions: '仅供本机使用的指令'),
      ),
    ),
  );
  return view.agents.single;
}

Future<AccountDirectory> roster(ConversationClient c) async =>
    (await c.read('')).accountDirectory;

Future<AccountAgent> findAgent(ConversationClient c, String label) =>
    until<AccountAgent>('account Agent $label', () async {
      final directory = await roster(c);
      final matches = directory.devices
          .expand((d) => d.agents)
          .where((a) => a.name == label);
      if (matches.isEmpty) return null;
      check(
        directory.devices.length == 1 && directory.ready,
        'unrelated account in directory',
      );
      final peer = directory.devices.single;
      check(
        peer.online && peer.id != directory.localDeviceId,
        'missing online device or self displayed',
      );
      final agent = matches.single;
      check(
        agent.deviceId == peer.id && agent.id.isNotEmpty,
        'unstable directory route',
      );
      check(!directory.toString().contains('仅供本机使用'), 'private prompt leaked');
      return agent;
    });

Future<void> main(List<String> args) async {
  final attachmentsOnly = args.length == 2 && args.first == '--attachments';
  final toolOnly = args.length == 2 && args.first == '--scoped-tools';
  final resumeOnly = args.length == 2 && args.first == '--resume-only';
  final backupOnly = args.length == 2 && args.first == '--archive-only';
  final groupRevisionOnly =
      args.length == 2 && args.first == '--group-revision-only';
  final offline = args.length == 2 && args.first == '--offline';
  final soak = args.length == 2 && args.first.startsWith('--soak=');
  final seconds = soak ? int.tryParse(args.first.substring(7)) : null;
  if (soak &&
      (!(Platform.isLinux || Platform.isMacOS) ||
          seconds == null ||
          seconds < 60 ||
          seconds > 14400)) {
    throw ArgumentError(
      'Use --soak=60..14400 with a Linux or macOS desktop Host.',
    );
  }
  if (soak &&
      [
        'ONAGENTS_TEST_PEER_HOST',
        'ONAGENTS_TEST_GGUF',
        'ONAGENTS_TEST_SINGLE_DESKTOP',
      ].any((key) => Platform.environment[key]?.isNotEmpty == true)) {
    throw ArgumentError(
      'Use the same three desktop Hosts and loopback inference for soak testing.',
    );
  }
  final process = await Process.start(
    'python3',
    [
      '-B',
      'account_cluster.py',
      File(
        offline ||
                soak ||
                groupRevisionOnly ||
                resumeOnly ||
                backupOnly ||
                toolOnly ||
                attachmentsOnly
            ? args.last
            : args.single,
      ).absolute.path,
    ],
    environment: backupOnly
        ? {"ONAGENTS_TEST_ARCHIVES": "1", "ONAGENTS_TEST_POSTGREST": "1"}
        : soak
        ? {
            'ONAGENTS_TEST_SOAK': '1',
            'ONAGENTS_TEST_POSTGREST': '1',
            'ONAGENTS_TEST_GROUP_MEMBERS': '1',
          }
        : groupRevisionOnly || toolOnly
        ? {'ONAGENTS_TEST_GROUP_MEMBERS': '1'}
        : null,
  );
  final stderrPump = process.stderr
      .transform(utf8.decoder)
      .listen(stderr.write);
  final input = StreamIterator(
    process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
  );
  Future<dynamic> response() async {
    check(
      await input.moveNext().timeout(const Duration(seconds: 30)),
      'fixture stopped',
    );
    return jsonDecode(input.current);
  }

  Future<dynamic> control(Map<String, dynamic> request) async {
    process.stdin.writeln(jsonEncode(request));
    return response();
  }

  try {
    final config = await response() as Map;
    final sockets = (config['sockets'] as Map).cast<String, String>();
    final owners = (config['owners'] as Map).cast<String, String>();
    ConversationClient client(String n, {String? owner}) => ConversationClient(
      NativeTransport('', sockets[n]!),
      owner ?? owners[n]!,
    );
    final a = client('A'), b = client('B'), c = client('C');
    if (attachmentsOnly) {
      await exerciseAttachments(a, b, c, control);
      return;
    }
    if (toolOnly) {
      await exerciseScopedTools(a, b, sockets['A']!, control);
      return;
    }
    if (resumeOnly) {
      await exerciseResume(a, b, c, control);
      return;
    }
    if (backupOnly) {
      await exerciseArchives(a, b, c, control);
      return;
    }
    if (groupRevisionOnly) {
      await save(a, '主编');
      await save(b, '审阅');
      final atB = await findAgent(a, '审阅');
      await control({'action': 'configure', 'host': 'A'});
      await until<bool>('Host A provider loaded', () async {
        final status = await a.transport.request(
          Command(version: protocolVersion, operation: Operation.SYNC),
        );
        return status.snapshot.apiDefault && status.snapshot.apiReady
            ? true
            : null;
      });
      await exerciseGoalReview(a, b, atB, control);
      await exerciseGoalReplan(a, b, control);
      await exerciseWorkspaceQueue(sockets['A']!, control);
      return;
    }
    await Future.wait([save(a, '同名编辑'), save(b, '同名编辑'), save(c, '其他用户')]);
    final both = await Future.wait([
      findAgent(a, '同名编辑'),
      findAgent(b, '同名编辑'),
    ]);
    final atB = both.first, atA = both.last;
    check(
      atB.id != atA.id && atB.deviceId != atA.deviceId,
      'reused device or Agent identity',
    );
    final outsider = await roster(c);
    check(
      outsider.ready && outsider.devices.isEmpty,
      'other user saw a shared device',
    );
    log(
      'PASS  3 Host processes, 2 independent sessions of one GitHub fixture user, isolated third account, identical names',
    );
    await save(b, '远端编辑', revision: 1);
    final renamed = await findAgent(a, '远端编辑');
    check(
      renamed.id == atB.id && renamed.deviceId == atB.deviceId,
      'renaming changed the destination',
    );
    log('PASS  renamed Agent preserved device and account Agent IDs');
    final remote = 'remote/${atB.id}';
    final opened = await a.read(remote);
    check(opened.remoteAgent.name == renamed.name, 'missing remote profile');
    if (soak) {
      await exerciseSoak(a, b, c, atA, atB, control, seconds!);
      return;
    }
    if (offline) {
      await exerciseOfflineDelivery(a, b, atA, atB, control);
      return;
    }
    if (Platform.environment['ONAGENTS_TEST_GGUF']?.isNotEmpty ?? false) {
      await a.send(remote, '请用一句话说明月亮为什么会发光。', id: a.newId());
      final reply = await until<ChatMessage>(
        'local GGUF inference on B',
        () async {
          final current = await a.read(remote);
          return current.pending == 0 ? current.messages.last : null;
        },
        seconds: 150,
      );
      check(
        reply.state == ChatState.POSTED &&
            reply.text.trim().isNotEmpty &&
            reply.author == remote,
        'GGUF did not produce an answer ${reply.text}',
      );
      check(
        await control({'action': 'inferences'}) == 0,
        'unexpected HTTP inference',
      );
      log('PASS  real remote GGUF on B → A  ${reply.text}');
      return;
    }
    const question = '仅在私聊里讨论的暗号是松果。';
    final firstId = a.newId();
    final pending = await a.send(remote, question, id: firstId);
    check(
      pending.pending != 0 &&
          pending.messages.length == 2 &&
          pending.messages.last.state == ChatState.REMOTE_PENDING,
      'missing remote placeholder',
    );
    final retry = await a.send(remote, question, id: firstId);
    check(retry.messages.length == 2, 'duplicate send appended');
    Future<ConversationView> answered(int n) async {
      final view = await until<ConversationView>('reply from B', () async {
        final view = await a.read(remote);
        return view.pending == 0 ? view : null;
      }, seconds: 70);
      check(
        view.messages.length == n * 2 &&
            view.messages.last.state == ChatState.POSTED &&
            view.messages.last.text == 'B · 第 $n 次回复',
        'wrong remote result ${view.messages.last}',
      );
      return view;
    }

    await answered(1);
    final relay = await control({'action': 'account_audit'}) as Map;
    check(
      relay['rows'] == 0 && (relay['frames'] as int) >= 4,
      'no live traffic or stored task data',
    );
    await control({'action': 'duplicate_live'});
    await a.send(remote, '请记住刚才的暗号。', id: a.newId());
    await answered(2);
    check(await control({'action': 'inferences'}) == 2, 'duplicate inference');
    final repeated = await control({'action': 'account_audit'}) as Map;
    check(
      (repeated['duplicates'] as int) > 0 && repeated['rows'] == 0,
      'no duplicates exercised',
    );
    final inputTexts = (await control({'action': 'texts'}) as List).join(' ');
    check(
      inputTexts.contains('松果') && inputTexts.contains('第 1 次回复'),
      'remote context missing',
    );
    check(
      !(await c.read('')).toString().contains('松果'),
      'private chat crossed accounts',
    );
    log(
      'PASS  two remote turns on B, retry and replay safe, A has no model, conversation context preserved',
    );
    await control({'action': 'hold'});
    final slow = await a.send(remote, '应停下的任务', id: a.newId());
    await until<bool>(
      'model started',
      () async => await control({'action': 'inferences'}) == 3 ? true : null,
    );
    Future<void> waitForActivity(DeviceActivity state) async {
      await until<bool>('B activity $state', () async {
        final dir = await roster(a);
        return dir.ready &&
                dir.devices.any(
                  (d) =>
                      d.id == atB.deviceId && d.online && d.activity == state,
                )
            ? true
            : null;
      }, seconds: 35);
    }

    // An explicit peer binary can predate activity reports.
    final sameBuild = !Platform.environment.containsKey(
      'ONAGENTS_TEST_PEER_HOST',
    );
    if (sameBuild) {
      await waitForActivity(DeviceActivity.ACTIVITY_BUSY);
      await exerciseInspection(a, b, running: true);
    }
    final stopped = await a.request(
      ConversationCommand(
        action: ConversationAction.CANCEL_REPLY,
        thread: remote,
        pending: slow.pending,
      ),
    );
    check(
      stopped.pending == 0 &&
          stopped.messages.last.state == ChatState.REPLY_STOPPED,
      'stop lost',
    );
    await a.send(remote, '新的问题', id: a.newId());
    final afterStop = await answered(4);
    check(
      afterStop.messages[5].state == ChatState.REPLY_STOPPED,
      'late answer overwrote stop',
    );
    await control({'action': 'release'});
    check(
      !(await control({'action': 'texts'}) as List).join().contains('应停下的任务'),
      'cancelled turn leaked to history',
    );
    if (sameBuild) {
      await waitForActivity(DeviceActivity.ACTIVITY_IDLE);
      check((await roster(c)).devices.isEmpty, 'activity crossed accounts');
      log(
        'PASS  A saw B busy and back online after cancellation, the other account saw neither state',
      );
    }
    log(
      'PASS  cancelled running model on B, followed by a new reply before the cancelled stream was released',
    );
    await control({'action': 'restart', 'host': 'B'});
    await findAgent(b, '同名编辑');
    await a.send(remote, '重启后的新消息', id: a.newId());
    await answered(5);
    check(
      (await control({'action': 'texts'}) as List).join().contains('松果'),
      'restart lost private history',
    );
    log('PASS  Host B recovered earlier turns after SIGKILL and restart');
    await exerciseVisibility(a, b, atB, control);
    await exerciseDirectoryPause(a, b, atB, control);
    if (sameBuild) {
      await exerciseSettings(a, b, remote);
    }
    await sharedGroup(a, b, c, atA, atB, control, sameBuild: sameBuild);
    try {
      await exerciseGoalReview(a, b, atB, control);
    } on ChatFailure catch (error) {
      throw StateError('Goal review failed: ${error.message}');
    }
    const paused = 'group/switch';
    await b.request(
      ConversationCommand(
        action: ConversationAction.SAVE_GROUP,
        thread: paused,
        group: ChatGroup(
          id: 'switch',
          name: '切换账号',
          agentIds: ['writer', 'remote/${atA.id}'],
          lead: 'writer',
        ),
      ),
    );
    final beforeSwitch = await control({'action': 'inferences'});
    await control({'action': 'hold'});
    await b.request(
      ConversationCommand(
        action: ConversationAction.START_GOAL,
        thread: paused,
        text: '未完成的目标',
      ),
    );
    await until<bool>(
      'local lead before account switch',
      () async => await control({'action': 'inferences'}) == beforeSwitch + 1
          ? true
          : null,
    );
    await control({'action': 'switch', 'other': true});
    var rejected = false;
    try {
      await b.read('');
    } on ChatFailure {
      rejected = true;
    }
    check(rejected, 'old account could still read the workspace');
    final otherB = client('B', owner: owners['C']);
    check(
      (await otherB.read('')).agents.isEmpty,
      'local profile crossed accounts',
    );
    await findAgent(otherB, '其他用户');
    await control({'action': 'release'});
    await control({'action': 'switch', 'other': false});
    await findAgent(b, '同名编辑');
    check(
      (await b.read('')).agents.single.member.name == '远端编辑',
      'restoring B lost its original profile',
    );
    log(
      'PASS  hot account switch invalidates old access and restores the right directory',
    );
    final cancelled = await b.read(paused);
    check(
      cancelled.hasGoal() &&
          cancelled.goal.state == GoalState.GOAL_STOPPED &&
          cancelled.messages.length == 2 &&
          cancelled.messages.last.state == ChatState.REPLY_STOPPED &&
          await control({'action': 'inferences'}) == beforeSwitch + 1,
      'old goal continued after account switch',
    );
    log(
      'PASS  account switch stopped a running goal and did not restart it on sign-in',
    );
    final beforeCrash = await control({'action': 'inferences'});
    await control({'action': 'hold'});
    await a.send(remote, '重启时正在生成的消息', id: a.newId());
    await until<bool>(
      'model started before Host restart',
      () async => await control({'action': 'inferences'}) == beforeCrash + 1
          ? true
          : null,
    );
    await control({'action': 'restart', 'host': 'B'});
    await findAgent(b, '同名编辑');
    final interrupted = await until<ConversationView>(
      'interrupted remote reply',
      () async {
        final view = await a.read(remote);
        return view.pending == 0 ? view : null;
      },
      seconds: 70,
    );
    check(
      interrupted.messages.last.state == ChatState.REPLY_FAILED &&
          await control({'action': 'inferences'}) == beforeCrash + 1,
      'Host restart repeated or lost the in-flight remote turn',
    );
    await control({'action': 'release'});
    await a.send(remote, '重启后继续处理的新消息', id: a.newId());
    final recovered = await until<ConversationView>(
      'new message after interrupted inference',
      () async {
        final view = await a.read(remote);
        return view.pending == 0 && view.messages.length == 14 ? view : null;
      },
      seconds: 70,
    );
    check(
      recovered.messages.last.state == ChatState.POSTED &&
          recovered.messages.last.text == 'B · 第 ${beforeCrash + 2} 次回复' &&
          await control({'action': 'inferences'}) == beforeCrash + 2,
      'Host did not continue with a new remote turn after restart',
    );
    log(
      'PASS  Host B restart failed the in-flight turn once and continued with the next message',
    );
    check(
      await control({'action': 'revoke', 'device': atB.deviceId}) == true,
      'unknown device',
    );
    await until<bool>('revocation', () async {
      final view = await roster(a);
      return view.ready && view.devices.isEmpty ? true : null;
    });
    rejected = false;
    try {
      await a.send(remote, '不应发出', id: a.newId());
    } on ChatFailure {
      rejected = true;
    }
    check(
      rejected && (await a.read(remote)).messages.length == 14,
      'revoked route sent or lost history',
    );
    log(
      'PASS  removing a device hides its profiles and blocks new sends while preserving history',
    );
    final audit = await control({'action': 'account_audit'}) as Map;
    final observed = (audit['observed'] as List).cast<String>().toSet();
    check(
      observed.containsAll({
        'device',
        'published name',
        'withdrawal',
        'sealed live frame',
      }),
      'missing account request coverage: $observed',
    );
    check(
      audit['rows'] == 0 && (audit['violations'] as List).isEmpty,
      'unexpected plaintext at account service: ${audit["violations"]}',
    );
    log(
      'PASS  account requests contain public profile updates and sealed chat envelopes without local-only markers',
    );
  } finally {
    await process.stdin.close();
    await input.cancel();
    final code = await process.exitCode.timeout(const Duration(seconds: 20));
    await stderrPump.cancel();
    check(code == 0, 'cluster exited with $code');
  }
}

Future<void> exerciseDirectoryPause(
  ConversationClient a,
  ConversationClient b,
  AccountAgent atB,
  Future<dynamic> Function(Map<String, dynamic>) control,
) async {
  final thread = 'remote/${atB.id}';
  final history = (await a.read(thread)).messages.toList();
  final before = await control({'action': 'inferences'});
  const draft = '暂时断网，等我确认后再发';
  await control({'action': 'directory_offline', 'offline': true});
  try {
    await Future.wait([
      for (final client in [a, b])
        until<bool>('paused directory', () async {
          final dir = await roster(client);
          if (!dir.syncPaused) return null;
          final device = dir.devices.single;
          check(
            !dir.ready &&
                !device.online &&
                device.lastSeenAt > 0 &&
                device.agents.isNotEmpty,
            'stale online device or missing cached profiles',
          );
          return true;
        }),
    ]);
    await a.draft(thread, draft);
    check(
      (await a.read(thread)).draft == draft &&
          (await a.read('')).agents.single.id == 'writer',
      'local data unavailable',
    );
    for (final operation in [
      () => a.send(thread, draft, id: a.newId()),
      () => a.request(
        ConversationCommand(
          action: ConversationAction.SAVE_GROUP,
          thread: 'group/stale-invite',
          group: ChatGroup(
            id: 'stale-invite',
            name: '待同步的邀请',
            lead: 'writer',
            agentIds: ['writer', thread],
          ),
        ),
      ),
    ]) {
      var rejected = false;
      try {
        await operation();
      } on ChatFailure {
        rejected = true;
      }
      check(rejected, 'cached directory authorized a new message or invite');
    }
  } finally {
    await control({'action': 'directory_offline', 'offline': false});
  }
  await Future.wait([
    for (final client in [a, b])
      until<bool>(
        'directory recovered',
        () async => (await roster(client)).ready ? true : null,
      ),
  ]);
  final recovered = await findAgent(a, '远端编辑');
  await findAgent(b, '同名编辑');
  final saved = await a.read(thread);
  check(
    recovered.id == atB.id &&
        recovered.deviceId == atB.deviceId &&
        saved.draft == draft &&
        saved.messages.length == history.length &&
        history.asMap().entries.every(
          (e) => saved.messages[e.key] == e.value,
        ) &&
        await control({'action': 'inferences'}) == before,
    'reconnect changed the route, lost history or sent a draft',
  );
  await a.draft(thread, '');
  log(
    'PASS  unavailable Agent directory retains drafts and history, refuses stale sends and invites, then reconnects without auto-send',
  );
}

Future<void> exerciseVisibility(
  ConversationClient a,
  ConversationClient b,
  AccountAgent atB,
  Future<dynamic> Function(Map<String, dynamic>) control,
) async {
  final thread = 'remote/${atB.id}';
  final history = (await a.read(thread)).messages.toList();
  final before = await control({'action': 'inferences'});
  final current = await b.read('');
  check(
    current.supportsAccountVisibility,
    'missing account visibility support',
  );
  final hidden = await save(
    b,
    '远端编辑',
    revision: current.agents.single.revision,
    hidden: true,
  );
  check(hidden.hiddenFromAccount, 'visibility not saved');
  await until<bool>('withdrawn profile but online device', () async {
    final dir = await roster(a);
    return dir.ready &&
            dir.devices.any(
              (device) =>
                  device.id == atB.deviceId &&
                  device.online &&
                  device.agents.isEmpty,
            )
        ? true
        : null;
  });
  final visibleAfterEdit = await save(b, '未公开的名称', revision: hidden.revision);
  check(visibleAfterEdit.hiddenFromAccount, 'legacy edit republished profile');
  await control({'action': 'restart', 'host': 'B'});
  await findAgent(b, '同名编辑');
  final restored = (await b.read('')).agents.single;
  check(restored.hiddenFromAccount, 'restart republished profile');
  for (final operation in [
    () async => a.send(thread, '已隐藏的成员不应收到', id: a.newId()),
    () async => a.request(
      ConversationCommand(
        action: ConversationAction.SAVE_GROUP,
        thread: 'group/invalid-invite',
        group: ChatGroup(
          id: 'invalid-invite',
          name: '不可见邀请',
          lead: 'writer',
          agentIds: ['writer', thread],
        ),
      ),
    ),
  ]) {
    var rejected = false;
    try {
      await operation();
    } on ChatFailure {
      rejected = true;
    }
    check(rejected, 'withdrew a profile but accepted a new request');
  }
  final retained = (await a.read(thread)).messages;
  check(
    retained.length == history.length &&
        history.asMap().entries.every(
          (entry) => retained[entry.key] == entry.value,
        ) &&
        await control({'action': 'inferences'}) == before,
    'withdrawal changed history or triggered inference',
  );
  final relisted = await save(
    b,
    '远端编辑',
    revision: restored.revision,
    hidden: false,
  );
  check(!relisted.hiddenFromAccount, 'unhide was ignored');
  final back = await findAgent(a, '远端编辑');
  check(
    back.id == atB.id && back.deviceId == atB.deviceId,
    'relisting changed route',
  );
  log(
    'PASS  visibility survives a legacy edit and restart, blocks DM and invite, retains history and original Agent identity',
  );
}

Future<void> sharedGroup(
  ConversationClient a,
  ConversationClient b,
  ConversationClient c,
  AccountAgent atA,
  AccountAgent atB,
  Future<dynamic> Function(Map<String, dynamic>) control, {
  required bool sameBuild,
}) async {
  const thread = 'group/workshop';
  final atBRoute = 'remote/${atB.id}';
  final atARoute = 'remote/${atA.id}';
  Future<ConversationView> saveGroup(
    ConversationClient client,
    List<String> ids,
    int revision,
  ) => client.request(
    ConversationCommand(
      action: ConversationAction.SAVE_GROUP,
      thread: thread,
      group: ChatGroup(
        id: 'workshop',
        revision: revision,
        name: '协作小组',
        agentIds: ids,
        lead: ids.last,
      ),
    ),
  );
  Future<ConversationView> rows(ConversationClient client, int n) =>
      until<ConversationView>('group transcript ($n messages)', () async {
        if (!(await client.read('')).groups.any((g) => g.id == 'workshop')) {
          return null;
        }
        final v = await client.read(
          thread,
          visibleThrough: sameBuild ? 0 : null,
        );
        if (v.messages.length != n ||
            v.pending != 0 ||
            v.messages.any((e) => e.state == ChatState.PUBLISHING)) {
          return null;
        }
        return v;
      }, seconds: 75);
  final group = (await saveGroup(a, ['writer', atBRoute], 0)).groups.single;
  check(
    group.homeDeviceId == atA.deviceId &&
        group.lead == atBRoute &&
        group.participants.length == 2,
    'wrong home',
  );
  final invite = (await rows(b, 0)).groups.single;
  check(
    invite.homeDeviceId == group.homeDeviceId &&
        invite.agentIds.first == atARoute &&
        invite.lead == 'writer',
    'wrong device projection',
  );
  check((await c.read('')).groups.isEmpty, 'unrelated user saw an invitation');
  var rejected = false;
  try {
    await saveGroup(b, ['writer'], 1);
  } on ChatFailure {
    rejected = true;
  }
  check(rejected, 'guest edited membership');
  await a.send(thread, '群内项目代号为蓝鹭', id: a.newId());
  await a.send(thread, '请分析项目', target: atBRoute, id: a.newId());
  final both = await Future.wait([rows(a, 3), rows(b, 3)]);
  final home = both.first;
  final copy = both.last;
  check(
    home.messages.last.state == ChatState.POSTED &&
        home.messages.last.author == atBRoute &&
        copy.messages.last.author == 'writer' &&
        copy.messages[1].target == 'writer' &&
        home.messages.last.text == copy.messages.last.text &&
        home.messages.last.text.contains('B ·'),
    'remote group reply not mirrored',
  );
  final prompt = (await control({'action': 'texts'}) as List).join();
  check(
    prompt.contains('蓝鹭') && !prompt.contains('松果'),
    'private and group context mixed',
  );
  log(
    'PASS  A and B see the same group, B responded with group-only history, C sees no group',
  );
  if (sameBuild) {
    check(
      home.unread[thread] == 1 && copy.unread[thread] == 3,
      'background polling accidentally read a group',
    );
    await a.read(thread, visibleThrough: home.messages.last.sequence);
    await until<bool>(
      'home read reaches B',
      () async => !(await b.read('')).unread.containsKey(thread) ? true : null,
    );
    log('PASS  explicit read on A cleared the corresponding group badge on B');
  }
  await control({'action': 'configure', 'host': 'A'});
  // Writing the test provider file and the Host's periodic reload are
  // separate events. Do not ask A to infer until it advertises readiness.
  await until<bool>('Host A provider loaded', () async {
    final status = await a.transport.request(
      Command(version: protocolVersion, operation: Operation.SYNC),
    );
    return status.snapshot.apiDefault && status.snapshot.apiReady ? true : null;
  });
  await a.draft(thread, '本机草稿');
  await control({'action': 'duplicate_live'});
  final guestPost = b.newId();
  final pending = await b.send(
    thread,
    'B 也可以提问',
    target: atARoute,
    id: guestPost,
  );
  check(
    pending.messages.last.state == ChatState.PUBLISHING,
    'member post missing pending status',
  );
  await b.send(thread, 'B 也可以提问', target: atARoute, id: guestPost);
  final guests = await Future.wait([rows(a, 5), rows(b, 5)]);
  check(guests.first.draft == '本机草稿', 'guest post overwrote the home draft');
  final homeReply = guests.first.messages.last;
  final guestReply = guests.last.messages.last;
  check(
    homeReply.author == 'writer' && guestReply.author == atARoute,
    'guest post replied from the wrong member',
  );
  check(
    homeReply.state == ChatState.POSTED && guestReply.state == ChatState.POSTED,
    'guest reply states: ${homeReply.state} / ${guestReply.state}',
  );
  final calls = await control({'action': 'inferences', 'host': 'A'});
  check(calls == 1, 'expected exactly one inference on A, got $calls');
  check(guestReply.text == 'A · 第 1 次回复', 'unexpected response on B');
  check(
    guests.first.messages.map((m) => m.text).join('|') ==
        guests.last.messages.map((m) => m.text).join('|'),
    'divergent group logs',
  );
  log(
    'PASS  guest post and @A executed once, identical transcript on both devices, untouched home draft',
  );
  if (sameBuild) {
    check(
      guests.first.unread[thread] == 2 && guests.last.unread[thread] == 2,
      'new group posts not accounted for',
    );
    final earlier = await b.read(
      thread,
      visibleThrough: copy.messages.last.sequence,
    );
    check(
      earlier.unread[thread] == 2,
      'stale group cursor consumed later posts',
    );
    await b.read(thread, visibleThrough: guestReply.sequence);
    await until<bool>(
      'guest read reaches the group home',
      () async => !(await a.read('')).unread.containsKey(thread) ? true : null,
    );
    final after = await a.read(thread, visibleThrough: 0);
    check(
      after.draft == '本机草稿' && after.messages.length == 5,
      'read cursor moved or overwrote content',
    );
    log(
      'PASS  stale view kept two new posts unread, B read them and A retained its private draft',
    );
  }
  final peerCount = await control({'action': 'inferences'});
  const objective = '协作编写科普资料';
  final start = ConversationCommand(
    action: ConversationAction.START_GOAL,
    thread: thread,
    text: objective,
  );
  final goalId = a.newId();
  final scheduled = await a.request(start, id: goalId);
  check(
    scheduled.goal.id == goalId &&
        scheduled.goal.steps.length == 3 &&
        scheduled.goal.steps.first.memberId == atBRoute,
    'wrong leader or goal budget',
  );
  await a.request(start, id: goalId);
  Future<ConversationView> completed(
    ConversationClient client,
    GoalState state,
    int expected,
  ) => until<ConversationView>('shared goal ${state.name}', () async {
    final v = await client.read(thread);
    if (v.goal.state == GoalState.GOAL_FAILED &&
        state != GoalState.GOAL_FAILED) {
      throw StateError('${v.goal.error} at step ${v.goal.current}');
    }
    return v.hasGoal() && v.goal.state == state && v.messages.length == expected
        ? v
        : null;
  }, seconds: 90);
  final progress = await Future.wait([
    completed(a, GoalState.GOAL_SUCCEEDED, 9),
    completed(b, GoalState.GOAL_SUCCEEDED, 9),
  ]);
  final ended = progress.first;
  check(
    ended.goal.current == 3 &&
        ended.goal.steps[1].assignment == '核对群里的关键事实并解释依据' &&
        ended.messages[6].author == atBRoute &&
        ended.messages[7].author == 'writer' &&
        ended.messages.last.author == atBRoute &&
        progress.last.goal.steps.first.memberId == 'writer',
    'missing handoff or wrong contributor',
  );
  check(
    ended.draft == '本机草稿' &&
        await control({'action': 'inferences'}) == peerCount + 2 &&
        await control({'action': 'inferences', 'host': 'A'}) == 2,
    'duplicate goal performed extra work or erased a draft',
  );
  check(
    (await control({'action': 'texts'}) as List).join().contains(
          'A · 第 2 次回复',
        ) &&
        (await control({'action': 'texts', 'host': 'A'}) as List)
            .join()
            .contains('核对群里的关键事实'),
    'lead and worker did not exchange outputs',
  );
  check(!(await c.read('')).hasGoal(), 'other account saw a goal');
  log(
    'PASS  one user goal produced B plan → A contribution → B synthesis with shared progress',
  );
  await control({'action': 'hold'});
  final invited = await b.request(
    ConversationCommand(
      action: ConversationAction.START_GOAL,
      thread: thread,
      text: '从 B 发起的目标',
    ),
  );
  check(
    invited.messages.last.state == ChatState.PUBLISHING,
    'guest goal did not queue',
  );
  await until<bool>(
    'running guest goal',
    () async =>
        await control({'action': 'inferences'}) == peerCount + 3 ? true : null,
  );
  final active = (await a.read(thread)).goal;
  check(
    active.state == GoalState.GOAL_ACTIVE && active.objective == '从 B 发起的目标',
    'wrong guest goal',
  );
  await a.request(
    ConversationCommand(
      action: ConversationAction.STOP_GOAL,
      thread: thread,
      goalId: active.id,
    ),
  );
  await completed(b, GoalState.GOAL_STOPPED, 11);
  await control({'action': 'release'});
  check(
    await control({'action': 'inferences', 'host': 'A'}) == 2,
    'stopped goal continued',
  );
  log(
    'PASS  a participant submitted a second goal and the home cancelled the running leader before handoff',
  );
  await saveGroup(a, ['writer'], 1);
  await until<bool>(
    'member removal',
    () async => (await b.read(thread)).groups.single.archived ? true : null,
  );
  rejected = false;
  try {
    await b.send(thread, '移除后禁止发言', id: b.newId());
  } on ChatFailure {
    rejected = true;
  }
  check(
    rejected && (await b.read(thread)).messages.length == 11,
    'removed device wrote or lost history',
  );
  log('PASS  removed member has read-only history');
}
