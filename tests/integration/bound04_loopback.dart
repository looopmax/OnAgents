// Two sandboxed macOS Host test processes, loopback QUIC and local Qwen only.
// The Python opt-in runner prepares disposable HOME directories and the model.
import 'dart:async';
import 'dart:io';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

import 'smoke_support.dart' show check, log;

const workerName = 'desktop::manager_recovery_fixture::loopback_worker';

class Node {
  Node(
    this.name,
    this.home,
    this.worker,
    this.inferenceBin,
    this.profile,
    this.temp,
  );
  final String name, home, worker, inferenceBin, profile, temp;
  Process? process;
  late final LocalSession session;
  bool _hasSession = false, _exited = false;
  String get socket => '$home/.local/share/onagents/host.sock';
  HostDirectory get directory => session.view!.hosts;
  String get id => directory.hostId;
  Collaboration get collaboration => directory.collaboration;

  Future<void> start() async {
    await Directory(home).create(recursive: true);
    process = await Process.start(
      'sandbox-exec',
      [
        '-f',
        profile,
        worker,
        '--exact',
        workerName,
        '--ignored',
        '--nocapture',
      ],
      workingDirectory: temp,
      includeParentEnvironment: false,
      environment: {
        'HOME': home,
        'CFFIXED_USER_HOME': home,
        'TMPDIR': temp,
        'PATH': '/usr/bin:/bin',
        'LANG': 'en_US.UTF-8',
        'ONAGENTS_RECOVERY_TEST': '1',
        'ONAGENTS_RECOVERY_INFERENCE_BIN': inferenceBin,
      },
    );
    unawaited(process!.exitCode.then((_) => _exited = true));
    unawaited(
      process!.stdout
          .transform(systemEncoding.decoder)
          .listen(stdout.write)
          .asFuture<void>(),
    );
    unawaited(
      process!.stderr
          .transform(systemEncoding.decoder)
          .listen(stderr.write)
          .asFuture<void>(),
    );
    // A 1.1 GB locally imported model is hash-checked during Host startup.
    final end = DateTime.now().add(const Duration(seconds: 180));
    while (DateTime.now().isBefore(end)) {
      try {
        final reply = await NativeTransport(
          '',
          socket,
        ).request(Command(version: protocolVersion, operation: Operation.SYNC));
        check(
          reply.error.isEmpty && reply.hasSnapshot(),
          '$name Host did not sync',
        );
        session = LocalSession(NativeTransport('', socket));
        await session.connect();
        _hasSession = true;
        check(session.online && id.length == 64, '$name identity missing');
        return;
      } on HarnessUnavailable {
        if (_exited) {
          throw StateError('$name Host worker exited before IPC was ready');
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    throw TimeoutException('$name Host socket was not ready');
  }

  Future<void> refresh() async {
    await session.refresh();
    check(
      session.online && session.view!.hasHosts(),
      '$name Host disconnected',
    );
  }

  Future<void> stop() async {
    if (process == null) return;
    if (_hasSession) session.dispose();
    process!.kill(ProcessSignal.sigterm);
    await process!.exitCode.timeout(const Duration(seconds: 10));
    process = null;
  }

  Future<Delivery> waitFor(
    String deliveryId,
    DeliveryPhase phase, {
    int seconds = 180,
  }) async {
    final deadline = DateTime.now().add(Duration(seconds: seconds));
    DeliveryPhase? last;
    while (DateTime.now().isBefore(deadline)) {
      await refresh();
      final match = collaboration.entries.where((e) => e.id == deliveryId);
      if (match.isNotEmpty) {
        final row = match.single;
        if (row.phase != last) {
          log('$name delivery phase ${row.phase.name}');
          last = row.phase;
        }
        if (row.phase == phase) return row;
        if (const {
          DeliveryPhase.RUN_FAILED,
          DeliveryPhase.REFUSED,
          DeliveryPhase.EXPIRED,
          DeliveryPhase.INVALIDATED,
          DeliveryPhase.WITHDRAWN,
        }.contains(row.phase)) {
          throw StateError(
            '$name delivery stopped at ${row.phase.name}; modelError=${session.view!.model.error}',
          );
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    throw TimeoutException('$name did not reach ${phase.name}');
  }

  Future<bool> control(
    HostAction action, {
    String hostId = '',
    String invite = '',
  }) async {
    await refresh();
    return session.manageHosts(
      directory,
      action,
      hostId: hostId,
      invitation: invite,
    );
  }

  AgentCard primary() =>
      collaboration.local.singleWhere((agent) => agent.slot == 'primary');
}

Future<void> pair(Node manager, Node member) async {
  check(await manager.control(HostAction.CREATE_INVITE), 'invite was refused');
  final invitation = manager.directory.invitation;
  check(
    invitation.isNotEmpty && manager.directory.managerAddress == '127.0.0.1',
    'loopback invite was not created',
  );
  check(
    await member.control(HostAction.JOIN_SPACE, invite: invitation),
    'loopback join failed',
  );
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (DateTime.now().isBefore(deadline)) {
    await manager.refresh();
    if (manager.directory.hasPending() &&
        manager.directory.pending.hostId == member.id) {
      break;
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  check(
    manager.directory.hasPending() &&
        manager.directory.pending.hostId == member.id,
    'member proof did not reach manager',
  );
  check(
    await manager.control(HostAction.CONFIRM_HOST, hostId: member.id),
    'manager did not approve member identity',
  );
  final ready = DateTime.now().add(const Duration(seconds: 25));
  while (DateTime.now().isBefore(ready)) {
    await manager.refresh();
    await member.refresh();
    if (manager.directory.peers.any((p) => p.hostId == member.id && p.online) &&
        member.directory.role == HostRole.PARTICIPANT) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  throw TimeoutException('paired QUIC peer did not become online');
}

Future<void> main(List<String> args) async {
  if (args.length != 4) {
    throw ArgumentError(
      'worker, inference executable, test root and sandbox profile required',
    );
  }
  final [worker, inferenceBin, root, profile] = args;
  final manager = Node(
    'manager',
    '$root/manager',
    worker,
    inferenceBin,
    profile,
    root,
  );
  final member = Node(
    'member',
    '$root/member',
    worker,
    inferenceBin,
    profile,
    root,
  );
  final nodes = [manager, member];
  final watch = Stopwatch()..start();
  try {
    await Future.wait(nodes.map((node) => node.start()));
    check(manager.id != member.id, 'isolated identities collided');
    await pair(manager, member);
    log('PASS  two isolated Hosts paired on loopback');

    check(
      await manager.session.submit(
        Operation.SAVE_MEMBER,
        member: Member(
          name: 'Qwen 本机验收',
          avatar: 2,
          instructions: '准确回答，简洁明了。',
        ),
      ),
      'manager profile setup failed',
    );
    check(
      await member.session.submit(
        Operation.SAVE_MEMBER,
        member: Member(name: '验收发起端', avatar: 1, instructions: '只发起测试任务。'),
      ),
      'member profile setup failed',
    );
    await manager.refresh();
    await member.refresh();
    for (final node in nodes) {
      final local = node.collaboration.local.single;
      check(
        await node.session.collaborate(
          node.directory,
          CollaborationAction.PUBLISH_AGENT,
          agent: local,
        ),
        '${node.name} profile publication failed',
      );
    }
    final model = manager.session.view!.model;
    check(
      model.engine && model.stage == InstallStage.READY,
      'manager does not report a ready local GGUF model',
    );
    final routeDeadline = DateTime.now().add(const Duration(seconds: 30));
    while (DateTime.now().isBefore(routeDeadline)) {
      await manager.refresh();
      await member.refresh();
      if (manager.collaboration.connected && member.collaboration.connected) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    check(
      manager.collaboration.connected && member.collaboration.connected,
      'direct QUIC collaboration did not connect',
    );
    log('PASS  both verified peer routes connected directly');

    final origin = member.primary();
    final target = member.collaboration.peers.singleWhere(
      (peer) => peer.hostId == manager.id,
    );
    final before = member.collaboration.entries.map((e) => e.id).toSet();
    check(
      await member.session.collaborate(
        member.directory,
        CollaborationAction.REQUEST_WORK,
        origin: origin,
        target: target,
        text: '请只用两个汉字回答：中国的首都是哪个城市？',
      ),
      'direct task submission failed: ${member.session.error}',
    );
    final request = member.collaboration.entries.singleWhere(
      (row) => row.outgoing && !before.contains(row.id),
    );
    final incoming = await manager.waitFor(
      request.id,
      DeliveryPhase.AWAITING_APPROVAL,
    );
    await member.waitFor(request.id, DeliveryPhase.AWAITING_APPROVAL);
    log(
      'PASS  direct QUIC task reached explicit approval (${watch.elapsedMilliseconds} ms)',
    );

    check(
      await manager.session.collaborate(
        manager.directory,
        CollaborationAction.ALLOW_RUN,
        delivery: incoming,
      ),
      'explicit execution approval failed',
    );
    final draft = await manager.waitFor(
      request.id,
      DeliveryPhase.PRIVATE_DRAFT,
    );
    final privateResult = await manager.session.readDelivery(
      manager.directory,
      draft,
    );
    final privateText = privateResult?.result ?? '';
    check(
      privateText.contains('北京'),
      'local Qwen inference did not produce the expected answer',
    );
    final senderDraft = member.collaboration.entries.singleWhere(
      (row) => row.id == request.id,
    );
    final hidden = await member.session.readDelivery(
      member.directory,
      senderDraft,
    );
    check(
      hidden != null && hidden.result.isEmpty,
      'private draft leaked before review',
    );
    log('PASS  local Qwen GGUF generated a private draft after approval');

    check(
      await manager.session.collaborate(
        manager.directory,
        CollaborationAction.SHARE_RESULT,
        delivery: draft,
      ),
      'explicit result sharing failed',
    );
    final shared = await member.waitFor(request.id, DeliveryPhase.SHARED);
    final returned = await member.session.readDelivery(
      member.directory,
      shared,
    );
    check(
      returned != null && returned.result == privateText,
      'reviewed result did not return over direct QUIC',
    );
    log('PASS  approved result returned to requester over QUIC');
  } finally {
    for (final node in nodes.reversed) {
      await node.stop();
    }
  }
}
