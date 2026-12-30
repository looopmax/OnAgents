// Runs only via ./tool/check_linux_hosts.sh --reconnect. No WAN or user data.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'hosts_smoke.dart' hide main;
import 'smoke_support.dart';

Future<void> main(List<String> args) async {
  final [path, dir, one, two, three] = args;
  binary = path;
  root = dir;
  final a = Node('A', one), b = Node('B', two), wrong = Node('other', three);
  const original = '192.168.88.1';
  const first = '192.168.88.11';
  const second = '192.168.88.12';
  Process? service;
  try {
    for (final host in [a, b, wrong]) {
      await host.start();
      if (host != b) {
        check(
          await host.session.submit(
            Operation.RENAME_DEVICE,
            text: '书房主机',
            device: host.session.view!.device,
          ),
          'rename test machine',
        );
      }
    }
    await associate(a, b);
    await wrong.manage(HostAction.CREATE_INVITE);
    final member = b.identity;
    final manager = a.identity;
    final space = b.directory.spaceId;
    final trust = b.directory.trustVersion;
    bool connected(HostDirectory h, String ip) =>
        !h.paused &&
        h.managerId == manager &&
        h.hostId == member &&
        h.spaceId == space &&
        h.trustVersion == trust &&
        h.managerAddress == ip &&
        h.peers.length == 1 &&
        h.peers.single.online &&
        h.peers.single.hostId == manager;
    await b.until((h) => connected(h, original), 'initial connection');
    // Move the actual listener. The old association must remain intact.
    await moveManager(a, original, first);
    await a.listener(address: first);
    await b.until((h) => !h.peers.single.online, 'old route went offline');
    final child = await Process.start(
      'nsenter',
      [
        '--target',
        two,
        '--net',
        '--',
        'python3',
        '-u',
        'recovery_directory.py',
        b.home,
      ],
      environment: {'NO_PROXY': '127.0.0.1', 'no_proxy': '127.0.0.1'},
    );
    service = child;
    child.stderr.listen(stderr.add);
    final lines = StreamIterator(
      child.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    Future<void> suggest(List<String> endpoints) async {
      child.stdin.writeln(
        jsonEncode({
          'manager': manager,
          'space': space,
          'endpoints': endpoints,
        }),
      );
      check(
        await lines.moveNext().timeout(const Duration(seconds: 6)) &&
            lines.current == 'ready',
        'directory did not start',
      );
    }

    await suggest([
      '203.0.113.1:47719',
      '10.1.5.7:47719',
      '192.168.88.2:47719',
      '192.168.88.3:47888',
      '192.168.88.3:47719',
      '$first:47719',
    ]);
    await b.until(
      (h) => h.notice.contains('保留') && h.checkingAddress.isEmpty,
      'refuse a different manager certificate',
    );
    check(
      b.directory.managerAddress == original &&
          b.directory.managerId == manager,
      'saved unverified suggestion',
    );
    check(
      b.directory.linkIssue == HostLinkIssue.LINK_IDENTITY,
      'incorrect certificate diagnosis ${b.directory.linkIssue.name}',
    );
    log(
      'PASS same-name device at a suggested address was rejected, saved route retained',
    );
    await b.until((h) => connected(h, first), 'automatic LAN reconnect');
    log(
      'PASS changed LAN address verified by original manager and membership without manual update',
    );
    await b.stop(crash: true);
    await b.start();
    await b.until((h) => connected(h, first), 'saved address after crash');
    log(
      'PASS verified address survived participant process loss, same host and space',
    );
    await b.manage(HostAction.PAUSE_LINKS);
    await b.stop();
    await moveManager(a, first, second);
    await suggest(['$second:47719']);
    await b.start();
    await Future<void>.delayed(const Duration(seconds: 3));
    await b.refresh();
    check(
      b.directory.paused &&
          b.directory.checkingAddress.isEmpty &&
          b.directory.managerAddress == first &&
          !b.directory.peers.single.online,
      'pause was bypassed',
    );
    check(
      !await b.session.manageHosts(b.directory, HostAction.RETRY_LINK),
      'retry bypassed pause',
    );
    await b.manage(HostAction.RESUME_LINKS);
    await b.until((h) => connected(h, second), 'second address change');
    log(
      'PASS pause survived restart and a second IP change, reconnect after explicit resume',
    );
    await lines.cancel();
  } finally {
    if (service != null) {
      await service.stdin.close();
      await service.exitCode.timeout(
        const Duration(seconds: 3),
        onTimeout: () {
          service!.kill();
          return -1;
        },
      );
    }
    for (final n in [wrong, b, a]) {
      await n.stop(crash: true);
    }
  }
}
