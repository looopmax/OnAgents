// Real Host processes on three isolated private interfaces. No mock peers.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'host_faults.dart';
import 'hosts_smoke.dart' as hosts;
import 'smoke_support.dart';

typedef Act = CollaborationAction;
typedef Phase = DeliveryPhase;
typedef Node = hosts.Node;

extension DirectHost on Node {
  Collaboration get hub => directory.collaboration;
  Delivery row(String id) => hub.entries.singleWhere((e) => e.id == id);

  Future<void> profile(
    String name, {
    String instructions = '简短回答，只给出答案。',
  }) async {
    check(
      await session.submit(
        Operation.SAVE_MEMBER,
        member: Member(
          name: name,
          avatar: name == '山雀'
              ? 1
              : name == '远山'
              ? 3
              : 2,
          instructions: instructions,
        ),
      ),
      'member setup failed',
    );
  }

  Future<void> publish() async {
    final card = hub.local.singleWhere((m) => m.slot == 'primary');
    check(card.address.isEmpty, 'already published');
    check(
      await session.collaborate(directory, Act.PUBLISH_AGENT, agent: card),
      'publication rejected',
    );
  }

  Future<String> sendTo(String peer, String text, {bool work = true}) async {
    final old = hub.entries.map((e) => e.id).toSet();
    final target = hub.peers.singleWhere((p) => p.hostId == peer);
    final ok = await session.collaborate(
      directory,
      work ? Act.REQUEST_WORK : Act.SEND_NOTE,
      origin: hub.local.singleWhere((p) => p.address.isNotEmpty),
      target: target,
      text: text,
    );
    check(ok, '$name submission failed ${session.error}');
    return hub.entries.singleWhere((e) => e.outgoing && !old.contains(e.id)).id;
  }

  Future<void> decide(String id, Act action) async {
    check(
      await session.collaborate(directory, action, delivery: row(id)),
      '$name rejected ${action.name} ${session.error}',
    );
  }

  Future<void> reaches(String id, Phase phase, {int seconds = 36}) async {
    final watch = Stopwatch()..start();
    while (watch.elapsed < Duration(seconds: seconds)) {
      await refresh();
      final items = hub.entries.where((e) => e.id == id);
      if (items.isNotEmpty && items.single.phase == phase) return;
      await Future<void>.delayed(const Duration(milliseconds: 160));
    }
    throw TimeoutException(
      '$name waiting for ${phase.name} current=${hub.entries.where((e) => e.id == id).firstOrNull?.phase.name} online=${hub.connected} peers=${hub.peers.length} ${directory.notice} ${hub.notice}',
    );
  }

  Future<void> linked() => until(
    (d) => d.collaboration.connected && d.collaboration.peers.length == 1,
    'one direct agent',
  );
}

class Timeline {
  Timeline(this.nodes);
  final List<Node> nodes;
  final watch = Stopwatch()..start();
  final events = <Map<String, Object>>[];
  Future<void> record(String stage) async {
    for (final n in nodes) {
      await n.refresh();
    }
    check(nodes.first.hub.entries.isEmpty, 'manager saw a delivery');
    events.add({
      'stage': stage,
      'ms': watch.elapsedMilliseconds,
      'nodes': [
        for (final n in nodes)
          {
            'node': n.name,
            'directory': n.hub.peers.length,
            'jobs': n.session.view!.total,
            'messages': [
              for (final e in n.hub.entries)
                {'out': e.outgoing, 'work': e.work, 'phase': e.phase.name},
            ],
          },
      ],
    });
    log('PASS $stage');
  }

  Future<void> write() async {
    final path = Platform.environment['ONAGENTS_TEST_TRACE'];
    if (path == null || path.isEmpty) return;
    await File(path).writeAsString(jsonEncode(events));
  }
}

Future<void> installFixture(Node n, String source) async {
  final dir = Directory('${n.home}/.local/share/onagents');
  await dir.create(recursive: true);
  await Process.run('chmod', ['700', dir.path]);
  final path = '${dir.path}/Qwen3-1.7B-Q4_K_M.gguf';
  await File(
    '${dir.path}/model-provider.json',
  ).writeAsString(jsonEncode({'mode': 'local_gguf'}));
  final result = await Process.run('ln', [source, path]);
  if (result.exitCode != 0) await File(source).copy(path);
}

Future<void> directPath(Node n, bool enabled) async {
  final result = await Process.run('nsenter', [
    '--target',
    n.namespace,
    '--net',
    '--',
    'ip',
    'route',
    enabled ? 'del' : 'add',
    'blackhole',
    '192.168.88.3/32',
  ]);
  check(result.exitCode == 0, 'isolated direct link setup failed');
}

// Only the packaged client is signalled. The service and sender keep running.
Future<Process> receiverWindow(Node receiver) async {
  final bundle = File(hosts.binary).parent;
  final client = await Process.start(
    'nsenter',
    ['--target', receiver.namespace, '--net', '--', '${bundle.path}/onagents'],
    workingDirectory: bundle.path,
    environment: {
      'HOME': receiver.home,
      'XDG_DATA_HOME': '${receiver.home}/.local/share',
      'DBUS_SESSION_BUS_ADDRESS': 'unix:path=${receiver.home}/no-bus',
      'GDK_BACKEND': 'x11',
      'LIBGL_ALWAYS_SOFTWARE': '1',
    },
  );
  unawaited(client.stdout.drain<void>());
  unawaited(client.stderr.drain<void>());
  try {
    final clock = Stopwatch()..start();
    while (clock.elapsed < const Duration(seconds: 25)) {
      final result = await Process.run('xdotool', [
        'search',
        '--all',
        '--onlyvisible',
        '--pid',
        '${client.pid}',
        '--name',
        r'^OnAgents$',
      ]);
      if (result.exitCode == 0 && (result.stdout as String).trim().isNotEmpty) {
        return client;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw TimeoutException('Missing packaged receiver window');
  } catch (_) {
    client.kill(ProcessSignal.sigkill);
    await client.exitCode.timeout(const Duration(seconds: 10));
    rethrow;
  }
}

bool get freezeUi => Platform.environment['ONAGENTS_TEST_FREEZE_UI'] == '1';

Future<void> approveWithIsolation(Node b, Node c, String id) async {
  final receiverId = c.identity;
  final transport = c.session.transport;
  final client = freezeUi ? await receiverWindow(c) : null;
  try {
    final old = c.directory.deepCopy();
    final row = c.row(id).deepCopy();
    await c.decide(id, Act.ALLOW_RUN);
    check(
      !await c.session.collaborate(old, Act.ALLOW_RUN, delivery: row),
      'replayed approval',
    );
    if (client == null) return;
    await c.reaches(id, Phase.EXECUTING);
    // No test-session polling or Flutter work on C may drive the model or network.
    c.session.dispose();
    check(client.pid != c.child!.pid, 'expected a separate process');
    check(client.kill(ProcessSignal.sigstop), 'cannot freeze receiver');
    final status = File('/proc/${client.pid}/status');
    bool frozen() => status.readAsStringSync().contains('T (stopped)');
    for (var i = 0; i < 50 && !frozen(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    check(frozen(), 'receiver did not stop');
    await b.reaches(id, Phase.PRIVATE_DRAFT, seconds: 120);
    final remote = await b.session.readDelivery(b.directory, b.row(id));
    check(remote != null && remote.result.isEmpty, 'private draft leaked');
    check(frozen(), 'UI unexpectedly resumed');
    log('PASS B saw only PRIVATE_DRAFT status with UI ${client.pid} frozen');
  } finally {
    if (client != null) {
      client.kill(ProcessSignal.sigkill);
      await client.exitCode.timeout(const Duration(seconds: 10));
    }
  }
  final note = await b.sendTo(receiverId, '工作台离线期间的消息', work: false);
  await b.reaches(note, Phase.DELIVERED);
  c.session = LocalSession(transport);
  await c.session.connect();
  check(
    c.session.online && c.identity == receiverId,
    'receiver lost its identity',
  );
  await c.reaches(note, Phase.DELIVERED);
  log('PASS B received an acknowledgement after the receiver UI was killed');
}

Future<void> modelRun(Node b, Node c, Timeline trace) async {
  check(c.session.ready, 'real inference unavailable');
  final id = await b.sendTo(c.identity, '请只用两个汉字回答，中国的首都是哪个城市？');
  await c.reaches(id, Phase.AWAITING_APPROVAL);
  await b.reaches(id, Phase.AWAITING_APPROVAL);
  await failWrite(c, WriteFault.approvalOrder, true);
  try {
    check(
      !await c.session.collaborate(
        c.directory,
        Act.ALLOW_RUN,
        delivery: c.row(id),
      ),
      'failed queue commit acknowledged an approval',
    );
  } finally {
    await failWrite(c, WriteFault.approvalOrder, false);
  }
  await c.stop(crash: true);
  await c.start();
  await c.linked();
  check(
    c.row(id).phase == Phase.AWAITING_APPROVAL && !c.session.working,
    'queue write failure persisted permission or started work',
  );
  await trace.record('approval_write_rolled_back');
  await approveWithIsolation(b, c, id);
  await c.reaches(id, Phase.PRIVATE_DRAFT, seconds: 120);
  await b.reaches(id, Phase.PRIVATE_DRAFT);
  final draft = await c.session.readDelivery(c.directory, c.row(id));
  final hidden = await b.session.readDelivery(b.directory, b.row(id));
  check(
    draft != null && draft.result.contains('北京'),
    'verified model did not answer the fixture',
  );
  check(hidden != null && hidden.result.isEmpty, 'private draft leaked');
  await trace.record('private_model_draft');
  await c.stop(crash: true);
  await c.start();
  await c.linked();
  check(c.row(id).phase == Phase.PRIVATE_DRAFT, 'restart lost private draft');
  await c.decide(id, Act.SHARE_RESULT);
  await b.reaches(id, Phase.SHARED);
  final same = await b.session.readDelivery(b.directory, b.row(id));
  check(same?.result == draft!.result, 'share was not the reviewed text');
  await trace.record('reviewed_result');

  final interrupted = await b.sendTo(
    c.identity,
    '请详细写一篇 900 字的散文，描写夏日小城从清晨到夜晚的变化。',
  );
  await c.reaches(interrupted, Phase.AWAITING_APPROVAL);
  await c.decide(interrupted, Act.ALLOW_RUN);
  await c.reaches(interrupted, Phase.EXECUTING);
  check(c.session.working, 'active reservation was invisible');
  check(
    !await c.session.submit(Operation.START, text: '并发请求'),
    'second worker started',
  );
  await c.stop(crash: true);
  await c.start();
  await c.linked();
  await c.reaches(interrupted, Phase.RUN_FAILED);
  await b.reaches(interrupted, Phase.RUN_FAILED);
  check(!c.session.working, 'uncertain model call replayed');
  await trace.record('crash_during_compute');
}

// An older 0.6 Host has a strict mailbox decoder. Keep A suspended so that
// neither version can claim work between approval and reopening the database.
Future<void> queuedDowngrade(Node a, Node b, Node c, String old) async {
  final receiver = c.identity;
  final id = await b.sendTo(receiver, '仅测试批准排队和版本切换。');
  await c.reaches(id, Phase.AWAITING_APPROVAL);
  final manager = a.child!;
  check(manager.kill(ProcessSignal.sigstop), 'cannot suspend test manager');
  try {
    await c.decide(id, Act.ALLOW_RUN);
    check(c.row(id).phase == Phase.AUTHORIZED, 'approval not queued');
    await c.stop(crash: true);
    await c.start(executable: old);
    check(
      c.identity == receiver && c.row(id).phase == Phase.AUTHORIZED,
      'previous Host lost queued work',
    );
    // The old writer cannot maintain new ordering metadata. Verify that
    // its refusal takes precedence over any earlier ordering information.
    await c.decide(id, Act.REFUSE_WORK);
    await c.stop();
    await c.start();
    check(
      c.identity == receiver && c.row(id).phase == Phase.REFUSED,
      'upgrade revived a refused job',
    );
  } finally {
    manager.kill(ProcessSignal.sigcont);
  }
  await c.linked();
  await b.linked();
  await b.reaches(id, Phase.REFUSED);
}

Future<void> withdrawDuringRun(Node b, Node c, Timeline trace) async {
  final id = await b.sendTo(c.identity, '请用九百字描述一年四季的风景。');
  await c.reaches(id, Phase.AWAITING_APPROVAL);
  await c.decide(id, Act.ALLOW_RUN);
  await c.reaches(id, Phase.EXECUTING);
  final worker = await inferenceProcess(c);
  await b.reaches(id, Phase.EXECUTING);
  await failWrite(c, WriteFault.mailbox, true);
  try {
    await b.decide(id, Act.WITHDRAW);
    await c.reaches(id, Phase.WITHDRAWN);
    await expectWorkerExit(worker);
    await b.refresh();
    check(
      !c.session.working && b.row(id).phase == Phase.WITHDRAWING,
      'withdrawal was ignored or acknowledged before commit',
    );
    await trace.record('withdrawal_stopped_worker_before_commit');
  } finally {
    await failWrite(c, WriteFault.mailbox, false);
  }
  await b.reaches(id, Phase.WITHDRAWN);
  await c.linked();
  check(c.row(id).phase == Phase.WITHDRAWN, 'lost committed withdrawal');
  await trace.record('withdrawal_acknowledged');
}

Future<void> revokeDuringRun(Node a, Node b, Node c, Timeline trace) async {
  final id = await b.sendTo(c.identity, '请用九百字详细描述江南小镇从早到晚的风景。');
  await c.reaches(id, Phase.AWAITING_APPROVAL);
  final version = c.directory.trustVersion;
  await failWrite(c, WriteFault.membership, true);
  try {
    await c.decide(id, Act.ALLOW_RUN);
    await c.reaches(id, Phase.EXECUTING);
    final worker = await inferenceProcess(c);
    await a.refresh();
    await a.manage(HostAction.REVOKE_HOST, target: b.identity);
    await c.reaches(id, Phase.INVALIDATED);
    check(
      c.directory.trustVersion == version && c.directory.notice.isNotEmpty,
      'failed transaction published new credentials',
    );
    check(
      !c.session.working && !c.hub.connected,
      'failed revocation left an active delivery',
    );
    await expectWorkerExit(worker);
    await trace.record('revocation_stopped_worker_before_commit');
  } finally {
    await failWrite(c, WriteFault.membership, false);
  }
  await c.until((d) => d.trustVersion > version, 'revocation commit retry');
  await c.stop(crash: true);
  await c.start();
  check(
    c.directory.trustVersion > version && c.row(id).phase == Phase.INVALIDATED,
    'restart lost the revocation',
  );
  await trace.record('revocation_commit_recovered');
}

Future<void> main(List<String> args) async {
  final [path, dir, one, two, three] = args;
  hosts.binary = path;
  hosts.root = dir;
  final a = Node('A', one),
      b = Node('B', two, allowProfile: true),
      c = Node('C', three, allowProfile: true);
  final nodes = [a, b, c];
  final fixture = Platform.environment['ONAGENTS_TEST_MODEL'];
  if (freezeUi) {
    check(
      fixture != null && Platform.environment['DISPLAY'] != null,
      'UI isolation requires a model and X11',
    );
  }
  final previous = Platform.environment['ONAGENTS_TEST_PREVIOUS_HOST'];
  if (previous != null) await mixedVersions(previous, one, two, three);
  final trace = Timeline(nodes);
  try {
    if (fixture != null) await installFixture(c, fixture);
    for (final n in nodes) {
      await n.start();
    }
    await hosts.associate(a, b);
    await hosts.associate(a, c);
    for (final n in nodes) {
      await n.until(hosts.complete, 'linked');
    }
    await b.profile('山雀');
    await c.profile('云杉');
    await b.listener();
    await c.listener();
    check(
      b.hub.local.single.address.isEmpty && c.hub.local.single.address.isEmpty,
      'implicit publication',
    );
    await trace.record('opt_in_only');
    await b.until(hosts.complete, 'directory after profile change');
    await withBusyPort(b, () async {
      check(
        !await b.session.collaborate(
          b.directory,
          Act.PUBLISH_AGENT,
          agent: b.hub.local.single,
        ),
        'published without a listening port',
      );
      await b.refresh();
      check(b.hub.local.single.address.isEmpty, 'unexpected publication');
      check(hosts.complete(b.directory), 'port conflict broke directory sync');
    });
    await b.listener();
    await trace.record('port_conflict_rejected');
    await b.publish();
    await b.listener(address: '192.168.88.2');
    await b.until((d) => d.collaboration.connected, 'routing sync');
    check(b.hub.peers.isEmpty, 'private profile disclosed');
    await c.publish();
    await c.listener(address: '192.168.88.3');
    await b.linked();
    await c.linked();
    check(
      b.hub.peers.single.name == '云杉' && c.hub.peers.single.name == '山雀',
      'incorrect address',
    );
    await trace.record('two_adverts');

    // These namespaces only have a connected /24. A probe with no local
    // route used to postpone its own retry forever on a publishing member.
    final manager = b.directory.managerAddress;
    final original = b.hub.local.single.address;
    await b.manage(HostAction.UPDATE_ROUTE, address: '10.0.0.1');
    await b.until(
      (d) => d.checkingAddress.isEmpty && d.collaboration.connected,
      'unroutable address rollback',
    );
    check(
      b.directory.managerAddress == manager &&
          b.hub.local.single.address == original,
      'failed probe changed a saved address',
    );
    await b.listener(address: '192.168.88.2');
    await b.manage(HostAction.UPDATE_ROUTE, address: manager);
    await b.linked();
    check(
      b.directory.checkingAddress.isEmpty &&
          b.directory.managerAddress == manager &&
          b.directory.managerId == a.identity &&
          b.hub.local.single.address == original,
      'retry lost a verified identity',
    );
    await trace.record('published_route_recovered');

    // A remains reachable throughout. B must not fall back to relaying
    // a private body through A if only the direct B-C path disappears.
    await directPath(b, false);
    final id = await b.sendTo(c.identity, '只发送到对方设备的消息。', work: false);
    await Future<void>.delayed(const Duration(seconds: 3));
    await trace.record('direct_path_blocked');
    check(
      b.row(id).phase == Phase.QUEUED &&
          c.hub.entries.isEmpty &&
          hosts.complete(b.directory),
      'unexpected relay',
    );
    final address = b.hub.local.single.address;
    await b.stop(crash: true);
    await directPath(b, true);
    await b.start();
    await b.linked();
    check(
      address == b.hub.local.single.address,
      'publication changed across restart',
    );
    await c.reaches(id, Phase.DELIVERED);
    await b.reaches(id, Phase.DELIVERED);
    check(
      c.hub.entries.length == 1 && !c.session.working,
      'duplicate note or auto-run',
    );
    await trace.record('durable_redelivery');
    final refused = await b.sendTo(c.identity, '请先让我确认。');
    await c.reaches(refused, Phase.AWAITING_APPROVAL);
    if (fixture == null) {
      check(
        !await c.session.collaborate(
          c.directory,
          Act.ALLOW_RUN,
          delivery: c.row(refused),
        ),
        'accepted work without local model',
      );
    }
    await c.decide(refused, Act.REFUSE_WORK);
    await b.reaches(refused, Phase.REFUSED);
    await trace.record('receiver_declined');

    final recall = await b.sendTo(c.identity, '待撤回任务');
    await c.reaches(recall, Phase.AWAITING_APPROVAL);
    await b.reaches(recall, Phase.AWAITING_APPROVAL);
    await b.decide(recall, Act.WITHDRAW);
    await b.reaches(recall, Phase.WITHDRAWN);
    await c.reaches(recall, Phase.WITHDRAWN);
    await trace.record('confirmed_withdrawal');

    final baseline = Platform.environment['ONAGENTS_TEST_BASELINE_HOST'];
    if (baseline != null) {
      check(fixture != null, 'downgrade test requires a model');
      await queuedDowngrade(a, b, c, baseline);
      await trace.record('queued_downgrade');
    }
    if (fixture != null) {
      await modelRun(b, c, trace);
      await withdrawDuringRun(b, c, trace);
    }
    final retired = await b.sendTo(c.identity, '更换职责后必须作废。');
    await c.reaches(retired, Phase.AWAITING_APPROVAL);
    final stale = b.hub.peers.single;
    await c.profile('云杉', instructions: '同名的新职责。');
    await c.listener();
    await b.reaches(retired, Phase.INVALIDATED);
    await c.reaches(retired, Phase.INVALIDATED);
    await c.publish();
    await b.linked();
    await c.linked();
    check(
      b.hub.peers.single.address != stale.address,
      'address reused after republish',
    );
    check(
      !await b.session.collaborate(
        b.directory,
        Act.SEND_NOTE,
        origin: b.hub.local.single,
        target: stale,
        text: '不能发给新地址',
      ),
      'stale address accepted',
    );
    await trace.record('retired_address');
    final blocked = await b.sendTo(c.identity, '移除设备后不得执行。');
    await c.reaches(blocked, Phase.AWAITING_APPROVAL);
    if (fixture == null) {
      await a.refresh();
      await a.manage(HostAction.REVOKE_HOST, target: b.identity);
    } else {
      await revokeDuringRun(a, b, c, trace);
    }
    await c.reaches(blocked, Phase.INVALIDATED);
    check(
      !await c.session.collaborate(
        c.directory,
        Act.ALLOW_RUN,
        delivery: c.row(blocked),
      ),
      'revocation ineffective',
    );
    await trace.record('revoked_before_execution');
    await trace.write();
  } finally {
    for (final n in nodes.reversed) {
      await n.stop(crash: true);
    }
  }
}

/// Optional compatibility fixture. Both processes use their original
/// trust database when upgraded, without copying any identity to a peer.
Future<void> mixedVersions(
  String old,
  String one,
  String two,
  String three,
) async {
  final a = Node('earlier-a', one),
      b = Node('member-b', two, allowProfile: true),
      c = Node('earlier-c', three, allowProfile: true);
  try {
    await a.start(executable: old);
    await b.start();
    await c.start(executable: old);
    await hosts.associate(a, b);
    await hosts.associate(a, c);
    await b.until(hosts.complete, 'presence-only manager');
    final original = a.identity;
    final other = c.identity;
    check(
      !b.directory.hasCollaboration() && b.directory.notice.isNotEmpty,
      'legacy manager incorrectly advertised routing',
    );
    await b.listener();
    await a.stop();
    await a.start();
    check(a.identity == original, 'upgrade changed manager identity');
    await b.until(
      (d) => hosts.complete(d) && d.hasCollaboration(),
      'upgraded manager',
    );
    await b.profile('山雀');
    await b.publish();
    await b.until(
      (d) => d.collaboration.connected && hosts.complete(d),
      'active address',
    );
    check(b.hub.peers.isEmpty, 'presence-only member became a recipient');
    await c.listener();
    await c.stop();
    await c.start();
    check(c.identity == other, 'upgrade changed participant identity');
    await c.until(
      (d) => hosts.complete(d) && d.hasCollaboration(),
      'upgraded peer',
    );
    await c.profile('云杉');
    await c.publish();
    await b.linked();
    await c.linked();
    final id = await b.sendTo(c.identity, '升级后直接联系。', work: false);
    await b.reaches(id, Phase.DELIVERED);
    await c.reaches(id, Phase.DELIVERED);
    log(
      'PASS v0.5 presence only, rolling upgrade, unchanged identities and v0.6 delivery',
    );
  } finally {
    for (final n in [c, b, a]) {
      await n.stop(crash: true);
    }
  }
}
