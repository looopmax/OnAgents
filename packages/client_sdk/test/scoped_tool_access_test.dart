import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:test/test.dart';
import 'dart:typed_data';

class _Port implements LocalTransport {
  final commands = <Command>[];
  String error = '';
  @override
  Future<void> start() async {}
  @override
  Future<Reply> request(Command command) async {
    commands.add(command);
    if (error.isNotEmpty) return Reply(version: command.version, error: error);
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

  test(
    'a file grant covers one read-only PREPARE and never a follow-up',
    () async {
      final port = _Port();
      final client = ScopedToolClient.forTask(port, taskId: 3, revision: 2);
      for (final kind in [
        AccessKind.ACCESS_READ,
        AccessKind.ACCESS_SORT,
        AccessKind.ACCESS_COUNT,
      ]) {
        await client.prepare(
          kind: kind,
          directory: '/tmp/input',
          target: 'one.txt',
          fileBookmark: [1, 4, 7],
        );
        final cmd = ToolAccessCommand.fromBuffer(
          port.commands.last.toolAccess.writeToBuffer(),
        );
        expect(cmd.fileBookmark, [1, 4, 7]);
        expect(cmd.hasDirectoryBookmark(), isFalse);
        expect(cmd.target, 'one.txt');
        expect(cmd.directory, '/tmp/input');
      }
      await client.allow('approved');
      expect(port.commands.last.toolAccess.hasFileBookmark(), isFalse);
    },
  );

  test(
    'mixed grants, missing scope or mutation with file permission stay local',
    () async {
      final port = _Port();
      final client = ScopedToolClient.forTask(port, taskId: 3, revision: 2);
      Future<ToolAccessReply> prepare({
        AccessKind kind = AccessKind.ACCESS_READ,
        String directory = '/tmp/input',
        List<int> file = const [1],
        List<int> folder = const [],
      }) => client.prepare(
        kind: kind,
        directory: directory,
        target: 'one.txt',
        directoryBookmark: folder,
        fileBookmark: file,
      );
      for (final kind in [
        AccessKind.ACCESS_WRITE,
        AccessKind.ACCESS_REMOVE,
        AccessKind.ACCESS_WEB,
      ]) {
        await expectLater(prepare(kind: kind), throwsArgumentError);
      }
      await expectLater(prepare(directory: ''), throwsArgumentError);
      await expectLater(prepare(folder: [1]), throwsArgumentError);
      await expectLater(prepare(file: Uint8List(16385)), throwsArgumentError);
      await expectLater(
        prepare(file: const [], folder: Uint8List(16385)),
        throwsArgumentError,
      );
      expect(port.commands, isEmpty);
    },
  );

  test(
    'known rejections remain actionable and unknown errors do not leak paths',
    () async {
      const expired = '所选文件或目录的访问权限已失效，请通过系统窗口重新选择。';
      final port = _Port()..error = expired;
      final client = ScopedToolClient.forTask(port, taskId: 3, revision: 2);
      await expectLater(
        client.list(),
        throwsA(
          isA<ScopedToolFailure>().having((e) => e.message, 'message', expired),
        ),
      );
      port.error = 'io /private/fixture/forbidden.txt';
      await expectLater(
        client.list(),
        throwsA(
          isA<FormatException>().having(
            (e) => e.toString(),
            'message',
            isNot(contains('fixture')),
          ),
        ),
      );
    },
  );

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
