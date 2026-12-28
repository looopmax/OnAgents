// Linux-only fault injection for the throwaway nodes from check_linux_hosts.sh.
import 'dart:async';
import 'dart:io';

import 'hosts_smoke.dart' show Node;
import 'smoke_support.dart';

/// Hold the real LAN port in just this node's throwaway namespace.
Future<void> withBusyPort(Node n, Future<void> Function() run) async {
  final holder = await Process.start('nsenter', [
    '--target',
    n.namespace,
    '--net',
    '--',
    'python3',
    '-c',
    '''
import socket, sys
with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
    sock.bind(('0.0.0.0', 47719))
    print("ready", flush=True)
    sys.stdin.read()
''',
  ]);
  try {
    await holder.stdout.first.timeout(const Duration(seconds: 5));
    await run();
  } finally {
    await holder.stdin.close();
    check(
      await holder.exitCode.timeout(const Duration(seconds: 5)) == 0,
      'cannot hold the Host port in the test namespace',
    );
  }
}

enum WriteFault { membership, approvalOrder, mailbox }

// Abort one specific write after SQLite has begun the transaction. All
// unrelated writes must still work, including a real worker's reservation.
Future<void> failWrite(Node n, WriteFault fault, bool fail) async {
  final database = '${n.home}/.local/share/onagents/hosts.sqlite3';
  final result = await Process.run('python3', [
    '-c',
    r"""
from pathlib import Path
import sqlite3, sys
db = Path(sys.argv[1]).resolve(strict=True)
assert db.is_relative_to('/tmp') and db.parents[4].name.startswith('oa-hosts-')
with sqlite3.connect(db.as_uri() + '?mode=rw', uri=True) as conn:
    if sys.argv[3] == 'false':
        conn.execute('DROP TRIGGER test_write_failure')
    elif sys.argv[2] == 'membership':
        conn.execute('''CREATE TRIGGER test_write_failure AFTER UPDATE OF book ON host_registration
            WHEN json_extract(CAST(new.book AS TEXT), '$.trust_version') >
                 json_extract(CAST(old.book AS TEXT), '$.trust_version')
            BEGIN SELECT RAISE(ABORT, 'test trust update'); END''')
    elif sys.argv[2] == 'approvalOrder':
        conn.execute('''CREATE TRIGGER test_write_failure AFTER INSERT ON host_approval_order
            BEGIN SELECT RAISE(ABORT, 'test approval ordering'); END''')
    elif sys.argv[2] == 'mailbox':
        conn.execute('''CREATE TRIGGER test_write_failure AFTER UPDATE OF state ON host_mailbox
            BEGIN SELECT RAISE(ABORT, 'test mailbox write'); END''')
    else:
        raise ValueError('unknown failure')
""",
    database,
    fault.name,
    fail.toString(),
  ]);
  check(
    result.exitCode == 0,
    'cannot configure storage failure: ${result.stderr}',
  );
}

Future<Directory> inferenceProcess(Node node) async {
  final watch = Stopwatch()..start();
  while (watch.elapsed < const Duration(seconds: 5)) {
    final children = await Process.run('pgrep', ['-P', '${node.child!.pid}']);
    check(children.exitCode <= 1, 'cannot inspect the receiver process');
    for (final pid in (children.stdout as String).trim().split('\n')) {
      if (pid.isEmpty) continue;
      final process = Directory('/proc/$pid');
      try {
        final cmd = File('${process.path}/cmdline').readAsStringSync();
        if (cmd.split('\x00').contains('--inference-worker')) return process;
      } on FileSystemException {
        // A short-lived worker can exit between enumeration and read.
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  throw TimeoutException('no isolated model process for ${node.name}');
}

Future<void> expectWorkerExit(Directory worker) async {
  final watch = Stopwatch()..start();
  while (worker.existsSync() && watch.elapsed < const Duration(seconds: 5)) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  check(!worker.existsSync(), 'revocation left a model process behind');
}
