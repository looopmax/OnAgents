import 'dart:io';
import 'package:onagents_demo/onagents_demo.dart';

Future<void> main(List<String> args) async {
  if (args.length != 1) throw ArgumentError('Pass path to onagents-interop');
  final result = await Process.run(args.single, ['emit'], stdoutEncoding: null);
  if (result.exitCode != 0) throw StateError(result.stderr.toString());
  final wire = <int>[...result.stdout as List<int>, 0xa0, 0x06, 0x07];
  final command = ClientCommand.fromBuffer(wire);
  checkVersion(command.protocolVersion);
  if (command.action != Action.APPROVE ||
      command.commandId != 'rust-1' ||
      command.roomId != 'weekly' ||
      command.taskId != 'task-1' ||
      command.revision != 1 ||
      command.sources.join(',') != '1,3') {
    throw StateError('Rust approval fixture mismatch');
  }
  final revision = ClientCommand(
    protocolVersion: wireVersion,
    commandId: 'dart-1',
    action: Action.REVISE,
    roomId: 'weekly',
    taskId: 'task-1',
    revision: 5,
    artifactVersion: 1,
    text: '风险优先',
  );
  for (final version in [wireVersion, wireVersion + 1]) {
    revision.protocolVersion = version;
    final process = await Process.start(args.single, ['check']);
    process.stdin.add([...revision.writeToBuffer(), 0xa0, 0x06, 0x07]);
    await process.stdin.close();
    final err = await process.stderr
        .transform(const SystemEncoding().decoder)
        .join();
    final ok = (await process.exitCode) == 0;
    if (ok != (version == wireVersion) ||
        (!ok && !err.contains('unsupported protocol version'))) {
      throw StateError('Rust version check failed: $err');
    }
  }
  stdout.writeln(
    'PASS: Rust → Dart approval, Dart → Rust revision, unknown field, incompatible version',
  );
}
