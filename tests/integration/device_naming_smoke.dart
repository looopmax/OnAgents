// From tests/integration on macOS:
// dart run device_naming_smoke.dart ../../target/aarch64-apple-darwin/debug/onagents-host
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

import 'account_smoke.dart' show roster, until;
import 'smoke_support.dart' show check, command, id, log, ok;

Future<DeviceNameResult> exchange(
  DeviceNaming client,
  AccountDevice target, {
  String name = '',
  int revision = 0,
  String? commandId,
}) async {
  var result = await client.perform(
    target,
    name.isEmpty
        ? DeviceNameAction.REQUEST_DEVICE_NAME
        : DeviceNameAction.SET_DEVICE_NAME,
    name: name,
    revision: revision,
    id: commandId,
  );
  return until<DeviceNameResult>('device name response', () async {
    if (result.state == DeviceNameState.NAME_PENDING) {
      result = await client.perform(
        target,
        DeviceNameAction.CHECK_DEVICE_NAME,
        requestId: result.requestId,
      );
    }
    return result.state == DeviceNameState.NAME_PENDING ? null : result;
  }, seconds: 32);
}

Future<void> blocked(
  DeviceNaming client,
  AccountDevice peer,
  int revision,
) async {
  try {
    final reply = await client.perform(
      peer,
      DeviceNameAction.SET_DEVICE_NAME,
      name: '不应写入',
      revision: revision,
    );
    check(
      reply.state == DeviceNameState.NAME_UNAVAILABLE ||
          reply.state == DeviceNameState.NAME_EXPIRED,
      'unauthorized request queued',
    );
  } on DeviceNameFailure {
    return;
  }
}

Future<String> systemComputerName() async {
  check(Platform.isMacOS, 'requires macOS');
  final system = await Process.run('/usr/sbin/scutil', [
    '--get',
    'ComputerName',
  ]);
  check(system.exitCode == 0, 'cannot read sharing name');
  final expected = String.fromCharCodes(
    (system.stdout as String).trim().runes.take(32),
  ).trimRight();
  check(
    DeviceNaming.validName(expected),
    'system name cannot be used as a profile',
  );
  return expected;
}

Future<void> main(List<String> args) async {
  final expected = await systemComputerName();
  // The fixture owns the only session files. Ignore optional model, live
  // service and alternate-binary overrides inherited from unrelated tests.
  final cluster = await Process.start(
    'python3',
    [
      '-B',
      File.fromUri(Platform.script.resolve('account_cluster.py')).path,
      File(args.single).absolute.path,
    ],
    includeParentEnvironment: false,
    environment: {
      'PATH': Platform.environment['PATH']!,
      'TMPDIR': '/private/tmp',
      'LANG': 'en_US.UTF-8',
    },
  );
  final errors = cluster.stderr.drain<void>();
  final lines = StreamIterator(
    cluster.stdout.transform(utf8.decoder).transform(const LineSplitter()),
  );
  Future<dynamic> response() async {
    check(
      await lines.moveNext().timeout(const Duration(seconds: 45)),
      'fixture exited',
    );
    return jsonDecode(lines.current);
  }

  Future<dynamic> control(String action, {String? device}) {
    cluster.stdin.writeln(
      jsonEncode({'action': action, 'host': 'B', 'device': device}),
    );
    return response();
  }

  try {
    final config = await response() as Map;
    final sockets = (config['sockets'] as Map).cast<String, String>();
    final owners = (config['owners'] as Map).cast<String, String>();
    ConversationClient client(String n) =>
        ConversationClient(NativeTransport('', sockets[n]!), owners[n]!);
    final a = client('A'), b = client('B'), c = client('C');
    final naming = DeviceNaming(a.transport, a.owner);
    Future<DeviceProfile> local(String n, [String? name]) async {
      final before = (await ok(
        sockets[n]!,
        command(Operation.SYNC),
      )).snapshot.device;
      if (name == null) return before;
      final rename = command(
        Operation.RENAME_DEVICE,
        revision: before.revision,
        text: name,
      )..deviceId = before.id;
      return (await ok(sockets[n]!, rename)).snapshot.device;
    }

    for (final label in ['A', 'B', 'C']) {
      check(
        (await local(label)).name == expected,
        'default does not match system sharing name',
      );
      await local(label, '相同显示名');
    }
    log(
      'PASS  default matches scutil ComputerName; three synthetic labels installed',
    );
    Future<AccountDevice> find(String name, {int after = 0}) =>
        until<AccountDevice>('directory heartbeat', () async {
          final d = await roster(a);
          if (!d.ready || d.syncPaused || d.devices.length != 1) return null;
          final peer = d.devices.single;
          return peer.online && peer.name == name && peer.lastSeenAt > after
              ? peer
              : null;
        });
    final target = await find('相同显示名');
    final localB = await local('B');
    final directoryB = await roster(b);
    check(
      directoryB.localDeviceId == target.id &&
          (await roster(c)).devices.isEmpty,
      'wrong account route',
    );
    final read = await exchange(naming, target);
    check(
      read.state == DeviceNameState.NAME_READY &&
          read.name == localB.name &&
          read.revision == localB.revision,
      'read mismatch',
    );
    final diagnostics = UnixSyncRpcClient(
      socketPath: File(
        sockets['A']!,
      ).parent.uri.resolve('sync.sock').toFilePath(),
    );
    final path = await until<String>('authenticated return path', () async {
      final status = await diagnostics.status();
      final routes = status['confirmed_routes'] as Map?;
      final route = routes?[target.id];
      if (route != 'quic' && route != 'relay') return null;
      check(
        !routes!.containsKey(directoryB.devices.single.id),
        'receipt incorrectly attributed to self',
      );
      return route as String;
    });
    log('PASS  signed device receipt returned over $path');
    const name = '远程命名的工作站';
    final writeId = id();
    final saved = await exchange(
      naming,
      target,
      name: name,
      revision: read.revision,
      commandId: writeId,
    );
    check(
      saved.state == DeviceNameState.NAME_READY &&
          saved.revision == read.revision + 1 &&
          saved.name == name,
      'rename failed',
    );
    final replay = await exchange(
      naming,
      target,
      name: name,
      revision: read.revision,
      commandId: writeId,
    );
    final renamed = await local('B');
    check(
      replay.state == DeviceNameState.NAME_READY &&
          replay.revision == saved.revision &&
          renamed.id == localB.id &&
          renamed.name == name &&
          renamed.revision == saved.revision &&
          (await local('A')).name == '相同显示名',
      'rename replay or same-name collision',
    );
    final peer = await find(name, after: target.lastSeenAt);
    check(
      peer.id == target.id &&
          peer.hostId == target.hostId &&
          (await roster(b)).localDeviceId == target.id,
      'changed account identity',
    );
    log(
      'PASS  request, CAS, replayed ID, heartbeat, stable account route and fingerprint',
    );
    await blocked(DeviceNaming(c.transport, c.owner), peer, renamed.revision);
    await blocked(DeviceNaming(a.transport, c.owner), peer, renamed.revision);
    await blocked(naming, peer.deepCopy()..hostId = '0' * 64, renamed.revision);
    check(
      (await local('B')).revision == renamed.revision,
      'foreign account or fingerprint renamed device',
    );

    // An intervening edit can even restore the exact same visible string.
    await local('B', '中间名称');
    final current = await local('B', name);
    final conflict = await exchange(
      naming,
      peer,
      name: '禁止覆盖',
      revision: renamed.revision,
    );
    check(
      conflict.state == DeviceNameState.NAME_CONFLICT &&
          conflict.name == name &&
          conflict.revision == current.revision &&
          (await local('B')).revision == current.revision,
      'stale revision overwrote local update',
    );
    await control('restart');
    final recovered = await local('B');
    check(
      recovered.id == localB.id &&
          recovered.name == name &&
          recovered.revision == current.revision,
      'restart restored automatic name',
    );
    log(
      'PASS  same-text stale edit rejected, account isolation, persisted restart',
    );
    await control('offline');
    await until<bool>('offline heartbeat', () async {
      final d = await roster(a);
      return d.ready && d.devices.length == 1 && !d.devices.single.online
          ? true
          : null;
    }, seconds: 85);
    await blocked(naming, peer, current.revision);
    check(
      await control('revoke', device: peer.id) == true,
      'revocation failed',
    );
    await until<bool>('revoked directory', () async {
      final d = await roster(a);
      return d.ready && d.devices.isEmpty ? true : null;
    });
    await blocked(naming, peer, current.revision);
    await control('online');
    await until<bool>(
      'revocation observed',
      () async => await control('revocation_observed') == true ? true : null,
    );
    check(
      (await local('B')).revision == current.revision,
      'revoked request executed after reconnect',
    );
    log('PASS  offline, revoked and reconnected device kept its local name');
  } finally {
    await cluster.stdin.close();
    await lines.cancel();
    final exit = await cluster.exitCode.timeout(const Duration(seconds: 25));
    await errors;
    check(exit == 0, 'fixture cleanup failed');
  }
}
