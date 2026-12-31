import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:test/test.dart';
import 'dart:typed_data';

class _Port implements LocalTransport {
  final commands = <Command>[];
  @override
  Future<void> start() async {}
  @override
  Future<Reply> request(Command command) async {
    commands.add(command);
    return Reply(version: command.version, toolAccess: ToolAccessReply());
  }
}

void main() {
  test('agent prepare uses scope and a 32 digit command id', () async {
    final port = _Port();
    final client = ScopedToolClient.forAgent(
      port,
      owner: 'profile',
      agentId: 'a1',
      revision: 8,
    );
    await client.prepare(
      kind: AccessKind.ACCESS_READ,
      directory: '/private',
      target: 'note.md',
    );
    final command = port.commands.single;
    expect(command.operation, Operation.REVIEW_TOOL);
    expect(command.commandId, matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(command.toolAccess.owner, 'profile');
    expect(command.toolAccess.agentId, 'a1');
    expect(command.toolAccess.revision, 8);
    expect(command.toolAccess.hasDirectoryBookmark(), isFalse);
  });

  test('task scope omits owner and follow-up has only receipt input', () async {
    final port = _Port();
    final client = ScopedToolClient.forTask(port, taskId: 12, revision: 3);
    await client.allow('receipt-1');
    final access = port.commands.single.toolAccess;
    expect(port.commands.single.toolAccess.taskId, 12);
    expect(port.commands.single.toolAccess.revision, 3);
    expect(access.owner, isEmpty);
    expect(access.agentId, isEmpty);
    expect(access.receipt, 'receipt-1');
    expect(access.kind, AccessKind.ACCESS_UNSPECIFIED);
    expect(access.directory, isEmpty);
    expect(access.target, isEmpty);
    expect(access.text, isEmpty);
    expect(port.commands.single.commandId, matches(RegExp(r'^[0-9a-f]{32}$')));
  });

  test('PREPARE can carry a transient directory bookmark', () async {
    final port = _Port();
    await ScopedToolClient.forTask(port, taskId: 12, revision: 3).prepare(
      kind: AccessKind.ACCESS_READ,
      directory: '/Volumes/External',
      target: 'note.md',
      directoryBookmark: [4, 8, 15, 16, 23, 42],
    );
    final access = port.commands.single.toolAccess;
    expect(access.hasDirectoryBookmark(), isTrue);
    expect(access.directoryBookmark, [4, 8, 15, 16, 23, 42]);
    expect(access.action, AccessAction.ACCESS_PREPARE);
    final roundTrip = ToolAccessCommand.fromBuffer(access.writeToBuffer());
    expect(roundTrip.directoryBookmark, access.directoryBookmark);
  });

  test('list all carries no receipt and missing scope is rejected', () async {
    final port = _Port();
    await ScopedToolClient.forTask(port, taskId: 12, revision: 3).list();
    expect(port.commands.single.toolAccess.action, AccessAction.ACCESS_LIST);
    expect(port.commands.single.toolAccess.receipt, isEmpty);
    expect(port.commands.single.commandId, matches(RegExp(r'^[0-9a-f]{32}$')));
    final binary = _WrongReply();
    await expectLater(
      binary.request(
        Command(
          operation: Operation.REVIEW_TOOL,
          toolAccess: ToolAccessCommand(action: AccessAction.ACCESS_LIST),
        ),
      ),
      throwsFormatException,
    );
    await expectLater(
      _UnexpectedPreview().request(
        Command(
          version: protocolVersion,
          operation: Operation.REVIEW_TOOL,
          toolAccess: ToolAccessCommand(action: AccessAction.ACCESS_LIST),
        ),
      ),
      throwsFormatException,
    );
  });
}

class _UnexpectedPreview extends BinaryTransport {
  @override
  Future<void> start() async {}
  @override
  Future<Uint8List> exchange(Uint8List body) async => Uint8List.fromList(
    Reply(
      version: protocolVersion,
      toolAccess: ToolAccessReply(mediaType: 'text/plain', content: [120]),
    ).writeToBuffer(),
  );
}

class _WrongReply extends BinaryTransport {
  @override
  Future<void> start() async {}
  @override
  Future<Uint8List> exchange(Uint8List body) async => Uint8List.fromList(
    Reply(version: protocolVersion, snapshot: Snapshot()).writeToBuffer(),
  );
}
