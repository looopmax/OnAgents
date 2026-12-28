// Runs only inside the network namespaces created by check_linux_hosts.sh.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

import 'smoke_support.dart';

late String binary;
late String root;

class Node {
  Node(this.name, this.namespace, {this.allowProfile = false});
  final bool allowProfile;
  final String name, namespace;
  String get home => '$root/$name';
  String get socket => '$home/.local/share/onagents/host.sock';
  Process? child;
  late LocalSession session;

  HostDirectory get directory => session.view!.hosts;
  String get identity => directory.hostId;

  Future<void> start({String? executable}) async {
    await Directory(home).create(recursive: true);
    final proc = await Process.start(
      'nsenter',
      ['--target', namespace, '--net', '--', executable ?? binary],
      environment: {'HOME': home, 'XDG_DATA_HOME': '$home/.local/share'},
    );
    child = proc;
    unawaited(proc.stdout.drain<void>());
    unawaited(proc.stderr.drain<void>());
    final end = DateTime.now().add(const Duration(seconds: 20));
    while (true) {
      try {
        final result = await send(socket, command(Operation.SYNC));
        check(
          result.hasSnapshot() && result.snapshot.hasHosts(),
          'missing Host directory',
        );
        break;
      } on HarnessUnavailable {
        if (DateTime.now().isAfter(end)) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    session = LocalSession(NativeTransport('', socket));
    await session.connect();
    check(
      session.online &&
          identity.length == 64 &&
          identity != session.view!.device.id,
      'bad identity',
    );
    check(!session.view!.hasDiscovery(), 'automatic discovery is forbidden');
  }

  Future<void> stop({bool crash = false}) async {
    final proc = child;
    if (proc == null) return;
    if (!crash) {
      final result = await send(socket, command(Operation.STOP_HOST));
      check(result.stopping, '$name failed graceful stop');
    } else {
      proc.kill(ProcessSignal.sigkill);
    }
    session.dispose();
    final code = await proc.exitCode.timeout(const Duration(seconds: 10));
    child = null;
    check(crash || code == 0, 'unexpected Host exit');
  }

  Future<void> refresh() async {
    await session.refresh();
    check(session.online, '$name lost local IPC');
    check(
      session.view!.total == 0 && (allowProfile || !session.view!.hasMember()),
      'remote operation modified workspace',
    );
  }

  Future<void> manage(
    HostAction action, {
    String? target,
    String? code,
    String? address,
  }) async {
    final ok = await session.manageHosts(
      directory,
      action,
      hostId: target,
      invitation: code,
      address: address,
    );
    check(ok, '$name rejected ${action.name} ${session.error}');
  }

  // Observe the actual private listener independently of the Host snapshot.
  Future<void> listener({String? address}) async {
    final watch = Stopwatch()..start();
    while (watch.elapsed < const Duration(seconds: 7)) {
      final result = await Process.run('nsenter', [
        '--target',
        namespace,
        '--net',
        '--',
        'ss',
        '-4Hlun',
        'sport = :47719',
      ]);
      check(result.exitCode == 0, 'cannot inspect isolated UDP listeners');
      final rows = (result.stdout as String).trim();
      if (address == null
          ? rows.isEmpty
          : !rows.contains('\n') && rows.contains('$address:47719')) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw TimeoutException('$name unexpected Host listener');
  }

  Future<void> until(bool Function(HostDirectory) ready, String label) async {
    final watch = Stopwatch()..start();
    while (watch.elapsed < const Duration(seconds: 24)) {
      await refresh();
      if (ready(directory)) return;
      await Future<void>.delayed(const Duration(milliseconds: 180));
    }
    throw TimeoutException(
      '$name $label role=${directory.role.name} peers=${directory.peers.length} ${directory.notice}',
    );
  }
}

Future<void> associate(Node manager, Node peer) async {
  await manager.refresh();
  await manager.manage(HostAction.CREATE_INVITE);
  await manager.listener(address: manager.directory.managerAddress);
  final invite = manager.directory.invitation;
  check(
    invite.isNotEmpty && manager.directory.secondsLeft <= 120,
    'invalid invitation',
  );
  await peer.manage(HostAction.JOIN_SPACE, code: invite);
  await manager.until(
    (d) => d.hasPending() && d.pending.hostId == peer.identity,
    'proof of possession',
  );
  check(manager.directory.invitation.isEmpty, 'ticket still exposed');
  await peer.refresh();
  check(
    peer.directory.role == HostRole.JOINING && peer.directory.peers.isEmpty,
    'unconfirmed member received roster',
  );
  final original = manager.directory.deepCopy();
  check(
    !await manager.session.manageHosts(
      original,
      HostAction.CONFIRM_HOST,
      hostId: manager.identity,
    ),
    'wrong target approved',
  );
  await manager.manage(HostAction.CONFIRM_HOST, target: peer.identity);
  check(
    !await manager.session.manageHosts(
      original,
      HostAction.CONFIRM_HOST,
      hostId: peer.identity,
    ),
    'stale control replay',
  );
  await peer.until(
    (d) => d.role == HostRole.PARTICIPANT && d.managerId == manager.identity,
    'admission',
  );
  check(manager.directory.spaceId == peer.directory.spaceId, 'split space');
}

bool complete(HostDirectory view) =>
    view.peers.length == 2 &&
    view.peers.every((p) => p.online) &&
    view.peers.map((p) => p.hostId).toSet().length == 2;

// Optional, sanitized timeline for reproducing the run. No endpoint, key,
// invitation, local paths, device names or actual Host IDs leave this test.
class Trace {
  Trace(this.nodes);
  final List<Node> nodes;
  final watch = Stopwatch()..start();
  final frames = <Map<String, Object>>[];

  void add(String label) {
    frames.add({
      'stage': label,
      'ms': watch.elapsedMilliseconds,
      'nodes': {
        for (final n in nodes)
          n.name: n.child == null
              ? null
              : {
                  'role': n.directory.role.name,
                  'rev': n.directory.trustVersion,
                  'paused': n.directory.paused,
                  'peers': {
                    for (final p in n.directory.peers)
                      nodes
                              .firstWhere((host) => host.identity == p.hostId)
                              .name:
                          p.online,
                  },
                },
      },
    });
  }

  Future<void> save() async {
    final path = Platform.environment['ONAGENTS_TEST_TRACE'];
    if (path != null) {
      await File(
        path,
      ).writeAsString(const JsonEncoder.withIndent('  ').convert(frames));
    }
  }
}

Future<void> moveManager(Node manager, String old, String next) async {
  for (final step in [('del', old), ('add', next)]) {
    final result = await Process.run('nsenter', [
      '--target',
      manager.namespace,
      '--net',
      '--',
      'ip',
      'addr',
      step.$1,
      '${step.$2}/24',
      'dev',
      'host0',
    ]);
    check(result.exitCode == 0, 'could not change test LAN address');
  }
  await manager.until(
    (d) => d.managerAddress == next,
    'rebind after IP change',
  );
}

Future<void> main(List<String> args) async {
  final [path, dir, one, two, three] = args;
  binary = path;
  root = dir;
  final a = Node('A', one), b = Node('B', two), c = Node('C', three);
  final other = Node('other', one);
  final nodes = [a, b, c];
  final trace = Trace(nodes);
  final wrong = Node('wrong', three);
  try {
    for (final host in nodes) {
      await host.start();
      check(
        host.directory.role == HostRole.STANDALONE &&
            host.directory.peers.isEmpty,
        'unexpected membership',
      );
    }
    final ids = nodes.map((n) => n.identity).toSet();
    check(ids.length == 3, 'identities collided');
    for (final host in nodes) {
      await host.listener();
    }
    trace.add('standalone');
    await associate(a, b);
    await a.until(
      (d) => d.peers.length == 1 && d.peers.single.online,
      'first admission',
    );
    trace.add('two');
    await associate(a, c);
    for (final n in nodes) {
      await n.until(complete, 'three-way directory');
      check(
        n.directory.trustVersion == 3 &&
            n.directory.peers.every(
              (p) => ids.contains(p.hostId) && p.hostId != n.identity,
            ),
        'invalid roster',
      );
    }
    await a.listener(address: '192.168.88.1');
    trace.add('three');
    log(
      'PASS Three independent Hosts share one authenticated directory without WAN',
    );
    check(
      !await b.session.manageHosts(
        b.directory,
        HostAction.REVOKE_HOST,
        hostId: c.identity,
      ),
      'participant removed a sibling',
    );
    check(
      await c.session.submit(
        Operation.RENAME_DEVICE,
        text: '书房主机',
        device: c.session.view!.device,
      ),
      'local rename failed',
    );
    await b.until(
      (d) => d.peers.any((p) => p.hostId == c.identity && p.name == '书房主机'),
      'profile update',
    );
    await c.manage(HostAction.PAUSE_LINKS);
    await b.until(
      (d) => d.peers.any((p) => p.hostId == c.identity && !p.online),
      'timeout',
    );
    await c.refresh();
    check(
      c.directory.paused && c.directory.peers.every((p) => !p.online),
      'paused Host retained live state',
    );
    await a.refresh();
    trace.add('paused');
    await c.manage(HostAction.RESUME_LINKS);
    await b.until(complete, 'resume');
    log('PASS Name propagation, manager-only removal, pause and rejoin');
    final managerId = a.identity;
    final memberId = b.identity;
    final space = a.directory.spaceId;
    final stale = a.directory.deepCopy();
    await a.stop(crash: true);
    await b.until((d) => d.peers.every((p) => !p.online), 'manager offline');
    await c.until((d) => d.peers.every((p) => !p.online), 'offline siblings');
    trace.add('offline');
    await other.start();
    await other.manage(HostAction.CREATE_INVITE);
    check(
      !await b.session.manageHosts(
        b.directory,
        HostAction.UPDATE_ROUTE,
        invitation: other.directory.invitation,
      ),
      'untrusted replacement accepted',
    );
    await Future<void>.delayed(const Duration(seconds: 3));
    await b.refresh();
    check(
      b.directory.managerId == managerId &&
          b.directory.peers.every((p) => !p.online),
      'address trusted as identity',
    );
    trace.add('impostor');
    await other.stop();
    await a.start();
    check(
      a.identity == managerId && a.directory.spaceId == space,
      'manager identity lost',
    );
    check(
      !await a.session.manageHosts(
        stale,
        HostAction.REVOKE_HOST,
        hostId: memberId,
      ),
      'pre-restart dialog accepted',
    );
    await a.until(complete, 'automatic manager recovery');
    await b.stop(crash: true);
    await b.start();
    check(
      b.identity == memberId && b.directory.managerId == managerId,
      'member identity lost',
    );
    await b.until(complete, 'automatic participant recovery');
    log(
      'PASS Restart recovery, pinned identity on address reuse and stale-dialog rejection',
    );
    await c.until(complete, 'full recovery');
    await a.until(complete, 'full directory');
    trace.add('recovered');

    // A wrong address is temporary. The old, authenticated one must remain
    // usable after a failed route update. A verified move must survive a crash.
    const prev = '192.168.88.1';
    const next = '192.168.88.11';
    await wrong.start();
    await wrong.manage(HostAction.CREATE_INVITE);
    check(
      !await b.session.manageHosts(
        b.directory,
        HostAction.UPDATE_ROUTE,
        address: '8.8.8.8',
      ),
      'public address accepted',
    );
    await b.manage(HostAction.UPDATE_ROUTE, address: '192.168.88.3');
    check(b.directory.managerAddress == prev, 'unvalidated address saved');
    await b.until(
      (d) => d.checkingAddress.isEmpty && d.notice.isNotEmpty,
      'wrong identity',
    );
    check(
      b.directory.managerAddress == prev,
      'corrupt address after failed probe',
    );
    await wrong.stop();
    await b.until(complete, 'original address recovery');
    await a.manage(HostAction.CREATE_INVITE);
    await moveManager(a, prev, next);
    check(
      a.directory.invitation.isEmpty && a.directory.secondsLeft == 0,
      'old invite survived rebind',
    );
    for (final member in [b, c]) {
      await member.refresh();
      await member.manage(HostAction.UPDATE_ROUTE, address: next);
      await member.until(
        (d) => d.managerAddress == next && d.checkingAddress.isEmpty,
        'new address',
      );
      check(
        member.directory.managerId == managerId &&
            member.directory.trustVersion == 3,
        'changed authority',
      );
    }
    await a.until(complete, 'manager at new IP');
    await b.stop(crash: true);
    await b.start();
    check(b.directory.managerAddress == next, 'new address not persisted');
    for (final n in nodes) {
      await n.until(complete, 'member recovery on new IP');
    }
    await a.listener(address: next);
    trace.add('moved');
    log(
      'PASS Wrong address rollback, live IP rebind, old invite invalidation and durable route',
    );

    await a.manage(HostAction.PAUSE_LINKS);
    await a.stop();
    await a.start();
    check(
      a.directory.paused && a.directory.managerAddress.isEmpty,
      'paused manager reopened network',
    );
    for (final n in nodes) {
      await n.until(
        (d) => d.peers.length == 2 && d.peers.every((p) => !p.online),
        'paused manager',
      );
    }
    await a.listener();
    trace.add('suspended');
    await a.manage(HostAction.RESUME_LINKS);
    for (final n in nodes) {
      await n.until(complete, 'resume persisted manager');
    }
    log(
      'PASS Persisted pause, restart with closed listener and explicit resume',
    );
    await a.manage(HostAction.REVOKE_HOST, target: memberId);
    await c.until(
      (d) =>
          d.trustVersion == 4 &&
          d.peers.length == 1 &&
          d.peers.single.hostId == managerId &&
          d.peers.single.online,
      'selective revocation',
    );
    await b.until((d) => d.peers.every((p) => !p.online), 'revocation');
    await b.stop();
    await b.start();
    await b.until((d) => d.notice.isNotEmpty, 'revocation after reconnect');
    check(
      b.directory.peers.every((p) => !p.online),
      'revocation did not survive reconnect',
    );
    await a.refresh();
    check(
      a.directory.peers.single.hostId == c.identity &&
          a.directory.peers.single.online,
      'healthy member lost',
    );
    trace.add('revoked');
    await b.manage(HostAction.LEAVE_SPACE);
    await associate(a, b);
    await c.until((d) => complete(d) && d.trustVersion == 5, 'new admission');
    check(b.identity == memberId, 'host identity rotated on re-admission');
    log(
      'PASS Live revocation, cold reconnect denied, explicit re-admission at revision 5',
    );
    for (final n in nodes) {
      await n.until(
        (d) => complete(d) && d.trustVersion == 5,
        'final convergence',
      );
    }
    trace.add('readmitted');
    check(
      !await a.session.manageHosts(a.directory, HostAction.LEAVE_SPACE),
      'non-empty space silently destroyed',
    );
    await a.manage(HostAction.REVOKE_HOST, target: b.identity);
    await a.manage(HostAction.REVOKE_HOST, target: c.identity);
    await a.listener();
    await a.manage(HostAction.LEAVE_SPACE);
    check(
      a.directory.role == HostRole.STANDALONE && a.directory.spaceId.isEmpty,
      'space still active',
    );
    await a.manage(HostAction.CREATE_INVITE);
    await a.listener(address: next);
    check(
      a.directory.spaceId != space &&
          a.identity == managerId &&
          a.directory.peers.isEmpty,
      'space or identity incorrectly reused',
    );
    await a.manage(HostAction.CANCEL_PAIRING);
    await a.listener();
    await a.manage(HostAction.LEAVE_SPACE);
    log(
      'PASS Kernel UDP scope, closed listener while paused or empty, safe space replacement',
    );
    await trace.save();
    for (final host in nodes) {
      await host.stop();
    }
  } finally {
    for (final host in [...nodes, other, wrong]) {
      final proc = host.child;
      if (proc != null) {
        proc.kill(ProcessSignal.sigkill);
        await proc.exitCode;
      }
    }
  }
}
