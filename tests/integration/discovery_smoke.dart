// Invoked by tool/check_linux_discovery.sh with two isolated Harness sockets.
import 'dart:async';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'smoke_support.dart';

Future<Snapshot> sync(String socket) async {
  final reply = await send(socket, command(Operation.SYNC));
  check(reply.error.isEmpty && reply.hasSnapshot(), 'SYNC failed');
  return reply.snapshot;
}

Future<DeviceProfile> rename(String socket, String name) async {
  final view = await sync(socket);
  check(!view.hasDiscovery(), 'unexpected discovery on startup');
  final device = view.device;
  check(
    view.total == 0 && !view.hasMember() && device.revision == 1,
    'expected an empty test workspace',
  );
  final reply = await ok(
    socket,
    command(Operation.RENAME_DEVICE, revision: device.revision, text: name)
      ..deviceId = device.id,
  );
  final updated = reply.snapshot.device;
  check(updated.name == name && updated.id == device.id, 'rename failed');
  return updated;
}

Future<String> start(String socket, DeviceProfile device) async {
  final cmd = command(Operation.DISCOVER_DEVICES, revision: device.revision)
    ..deviceId = device.id;
  final view = (await ok(socket, cmd)).snapshot.discovery;
  check(
    view.activityId == cmd.commandId &&
        view.secondsLeft > 0 &&
        view.secondsLeft <= 120,
    'invalid discovery window',
  );
  return view.activityId;
}

Command end(String id) =>
    command(Operation.END_DISCOVERY)..expectedActivity = id;

Future<DiscoveryView> until(String socket, int count, int seconds) async {
  final clock = Stopwatch()..start();
  while (clock.elapsed < Duration(seconds: seconds)) {
    final view = await sync(socket);
    check(view.hasDiscovery(), 'discovery ended unexpectedly');
    if (view.discovery.nearby.length == count) return view.discovery;
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  throw TimeoutException('expected $count nearby devices');
}

Future<String> observe(String socket, DeviceProfile peer) async {
  final found = (await until(socket, 1, 9)).nearby.single;
  check(
    found.name == peer.name &&
        found.platform == peer.platform &&
        found.token.length == 32 &&
        found.token != peer.id,
    'unexpected peer details',
  );
  return found.token;
}

Future<void> main(List<String> sockets) async {
  final [a, b] = sockets;
  final first = await rename(a, '书房工作站');
  final second = await rename(b, '客厅电脑');
  check(first.id != second.id, 'expected independent device profiles');
  final sessionA = await start(a, first);
  check(!(await sync(b)).hasDiscovery(), 'peer opted in without consent');
  check((await sync(a)).discovery.nearby.isEmpty, 'discovered self');
  final sessionB = await start(b, second);
  final initial = await observe(a, second);
  check(initial != await observe(b, first), 'unexpected token reuse');
  log('two-way discovery across isolated interfaces');
  final stopped = (await ok(b, end(sessionB))).snapshot;
  check(!stopped.hasDiscovery(), 'peer discovery stayed open');
  final active = await until(a, 0, 16);
  check(active.activityId == sessionA, 'losing the peer ended local discovery');
  log('peer expired while local discovery stayed open');
  final again = await start(b, second);
  check(again != sessionB, 'discovery activity not renewed');
  final staleStart = command(
    Operation.DISCOVER_DEVICES,
    revision: second.revision,
    commandId: sessionB,
  )..deviceId = second.id;
  check((await send(b, staleStart)).error.isNotEmpty, 'stale start accepted');
  check((await send(b, end(sessionB))).error.isNotEmpty, 'stale stop accepted');
  check((await sync(b)).discovery.activityId == again, 'active window changed');
  check(initial != await observe(a, second), 'peer reused its previous token');
  await observe(b, first);
  await ok(b, end(again));
  await ok(a, end(sessionA));
  for (final path in sockets) {
    final state = await sync(path);
    check(!state.hasDiscovery() && state.total == 0, 'unexpected side effect');
    check(
      (await ok(path, command(Operation.STOP_HOST))).stopping,
      'stop failed',
    );
  }
  log(
    'PASS: rejoined with a new token, stale commands rejected, no tasks created',
  );
}
