import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

final random = Random.secure();

String id() =>
    List.generate(16, (_) => random.nextInt(16).toRadixString(16)).join();
void check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

void log(String message) => stdout.writeln('[local-smoke] $message');

Future<Reply> send(String socketPath, Command command) =>
    NativeTransport('', socketPath).request(command);

Command command(
  Operation op, {
  int task = 0,
  int revision = 0,
  int draft = 0,
  Member? member,
  Team? team,
  String text = '',
  List<String> paths = const [],
  String? commandId,
  TaskTools? tools,
  String? expectedRecipient,
}) => Command(
  version: 3,
  commandId: commandId ?? id(),
  operation: op,
  taskId: task,
  revision: revision,
  draftVersion: draft,
  member: member,
  team: team,
  text: text,
  paths: paths,
  tools: tools,
  expectedRecipient: expectedRecipient,
);

Future<Reply> ok(String socket, Command cmd) async {
  final reply = await send(socket, cmd);
  check(
    reply.error.isEmpty,
    '${cmd.operation.name} failed (Host returned an error)',
  );
  log('${cmd.operation.name} ok');
  return reply;
}

Future<Reply> waitFor(
  String socket,
  bool Function(Reply) done,
  String label,
) async {
  final end = DateTime.now().add(const Duration(minutes: 4));
  while (DateTime.now().isBefore(end)) {
    try {
      final reply = await send(socket, command(Operation.SYNC));
      check(reply.error.isEmpty, 'SYNC failed (Host returned an error)');
      if (reply.snapshot.model.error.isNotEmpty) {
        throw StateError(reply.snapshot.model.error);
      }
      if (reply.snapshot.selected.error.isNotEmpty) {
        throw StateError(reply.snapshot.selected.error);
      }
      if (done(reply)) {
        log(label);
        return reply;
      }
    } on HarnessUnavailable {
      // Startup and restart may take a moment to bind the private socket.
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }
  throw TimeoutException('timed out waiting for $label');
}

Task selected(Reply r) {
  check(r.hasSnapshot() && r.snapshot.hasSelected(), 'no selected task');
  return r.snapshot.selected;
}
