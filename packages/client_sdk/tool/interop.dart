// Tool-only Dart VM adapter for tests/interop. The SDK library has no dart:io.
import 'dart:io';
import 'dart:typed_data';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';

class _Fixture extends BinaryTransport {
  _Fixture(this.path);
  final String path;

  @override
  Future<void> start() => throw StateError('The fixture cannot launch a Host.');

  @override
  Future<Uint8List> exchange(Uint8List body) async {
    final fixture = await Process.start(path, ['local']);
    final errors = fixture.stderr
        .transform(const SystemEncoding().decoder)
        .join();
    final response = fixture.stdout.fold<BytesBuilder>(
      BytesBuilder(),
      (buf, data) => buf..add(data),
    );
    // Unknown fields must not stop the two languages from exchanging bodies.
    fixture.stdin.add([...body, 0xa0, 0x06, 0x07]);
    await fixture.stdin.close();
    final result = await response;
    if (await fixture.exitCode != 0) throw StateError(await errors);
    result.add([0xa0, 0x06, 0x07]);
    return result.takeBytes();
  }
}

Future<void> main(List<String> args) async {
  final reply = await _Fixture(args.single).request(
    Command(
      version: protocolVersion,
      commandId: 'answer-7',
      taskId: 7,
      revision: 2,
      operation: Operation.SUBMIT_INPUT,
      uiEvent: UiEvent(
        version: 1,
        surfaceId: '7-7-1',
        action: 1,
        answers: [
          UiAnswer(fieldId: 1, selection: UiSelection(indices: [2])),
          UiAnswer(fieldId: 2, text: '书房'),
        ],
      ),
    ),
  );
  final task = reply.snapshot.selected;
  final form = task.interaction.surface;
  if (task.row.id != 7 ||
      task.row.revision != 3 ||
      task.row.stage != Stage.RUNNING ||
      form.id != '7-7-1' ||
      form.fields.first.kind != UiKind.SINGLE ||
      form.fields.first.options[1] != '下午' ||
      task.interaction.response.answers.last.text != '书房') {
    throw StateError('Rust and Dart disagree on the v3 result.');
  }
  stdout.writeln('PASS  Dart SDK ↔ Rust protobuf v3 and UI v1');
}
