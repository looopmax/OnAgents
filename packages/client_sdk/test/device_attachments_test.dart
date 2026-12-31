import 'dart:typed_data';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:test/test.dart';

class _Port implements LocalTransport {
  final commands = <Command>[];
  late Future<Reply> Function(Command) respond;
  @override
  Future<void> start() async {}
  @override
  Future<Reply> request(Command command) {
    commands.add(command);
    return respond(command);
  }
}

AccountDevice _peer() => AccountDevice(
  id: 'device-1',
  hostId: 'a' * 64,
  name: 'MacBook One',
  platform: 'macOS',
);

AttachmentCard _card({int? expires}) => AttachmentCard(
  id: 'a' * 32,
  revision: 4,
  name: 'review.md',
  mediaType: 'text/plain',
  bytes: 2,
  expires: expires ?? DateTime.now().millisecondsSinceEpoch ~/ 1000 + 600,
  kind: AccessKind.ACCESS_READ,
);

Reply _reply(AttachmentReply attachment) =>
    Reply(version: protocolVersion, attachment: attachment);

void main() {
  test('OFFER contains only the scoped source receipt', () async {
    final port = _Port()
      ..respond = (_) async =>
          _reply(AttachmentReply(state: AttachmentState.ATTACHMENT_READY));
    final client = ScopedToolClient.forTask(port, taskId: 9, revision: 3);
    await DeviceAttachments(
      port,
      'owner-1',
      _peer(),
    ).offer(client, 'receipt-7');
    final command = port.commands.single;
    expect(command.operation, Operation.DEVICE_ATTACHMENT);
    expect(command.commandId, matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(command.attachment.action, AttachmentAction.ATTACHMENT_OFFER);
    expect(command.attachment.owner, 'owner-1');
    expect(command.attachment.deviceId, 'device-1');
    expect(command.attachment.hostId, 'a' * 64);
    final source = command.attachment.source;
    expect(source.taskId, 9);
    expect(source.revision, 3);
    expect(source.receipt, 'receipt-7');
    expect(source.owner, isEmpty);
    expect(source.agentId, isEmpty);
    expect(source.directory, isEmpty);
    expect(source.target, isEmpty);
    expect(source.text, isEmpty);
  });

  test(
    'OPEN sends once and polls the same request for the bounded preview',
    () async {
      // The real Host freezes the lease deadline when the card is offered.
      final card = _card();
      final port = _Port()
        ..respond = (command) async {
          if (command.attachment.action == AttachmentAction.ATTACHMENT_OPEN) {
            return _reply(
              AttachmentReply(
                state: AttachmentState.ATTACHMENT_PENDING,
                requestId: command.commandId,
              ),
            );
          }
          return _reply(
            AttachmentReply(
              state: AttachmentState.ATTACHMENT_READY,
              cards: [card.deepCopy()],
              content: [65, 66],
              leaseSeconds: 8,
            ),
          );
        };
      final result = await DeviceAttachments(
        port,
        'owner-1',
        _peer(),
      ).open(card);
      expect(result.content, [65, 66]);
      expect(result.leaseSeconds, 8);
      expect(port.commands.map((c) => c.attachment.action), [
        AttachmentAction.ATTACHMENT_OPEN,
        AttachmentAction.ATTACHMENT_POLL,
      ]);
      expect(port.commands[1].attachment.requestId, port.commands[0].commandId);
      expect(
        port.commands.every(
          (c) => RegExp(r'^[0-9a-f]{32}$').hasMatch(c.commandId),
        ),
        isTrue,
      );
      expect(
        port.commands.map((c) => c.commandId).toSet().length,
        port.commands.length,
      );
    },
  );

  test('OPEN rejects a changed source deadline even for the same id', () async {
    final card = _card();
    final port = _Port()
      ..respond = (command) async {
        if (command.attachment.action == AttachmentAction.ATTACHMENT_OPEN) {
          return _reply(
            AttachmentReply(
              state: AttachmentState.ATTACHMENT_PENDING,
              requestId: command.commandId,
            ),
          );
        }
        return _reply(
          AttachmentReply(
            state: AttachmentState.ATTACHMENT_READY,
            cards: [card.deepCopy()..expires = card.expires + 1],
            content: [65, 66],
            leaseSeconds: 8,
          ),
        );
      };
    await expectLater(
      DeviceAttachments(port, 'owner-1', _peer()).open(card),
      throwsA(isA<AttachmentFailure>()),
    );
  });

  test('LIST polls pending once and requires a short lease', () async {
    final port = _Port()
      ..respond = (command) async =>
          command.attachment.action == AttachmentAction.ATTACHMENT_LIST
          ? _reply(
              AttachmentReply(
                state: AttachmentState.ATTACHMENT_PENDING,
                requestId: command.commandId,
              ),
            )
          : _reply(
              AttachmentReply(
                state: AttachmentState.ATTACHMENT_READY,
                cards: [_card()],
                leaseSeconds: 12,
              ),
            );
    final result = await DeviceAttachments(port, 'owner-1', _peer()).list();
    expect(result.cards.single.name, 'review.md');
    expect(result.leaseSeconds, 12);
    expect(
      port.commands.last.attachment.action,
      AttachmentAction.ATTACHMENT_POLL,
    );
  });

  test('OUTBOX and WITHDRAW are local metadata decisions', () async {
    final port = _Port()
      ..respond = (_) async =>
          _reply(AttachmentReply(state: AttachmentState.ATTACHMENT_READY));
    final client = DeviceAttachments(port, 'owner-1', _peer());
    await client.outbox();
    await client.withdraw(_card());
    expect(port.commands.map((c) => c.attachment.action), [
      AttachmentAction.ATTACHMENT_OUTBOX,
      AttachmentAction.ATTACHMENT_WITHDRAW,
    ]);
    expect(port.commands.last.attachment.id, _card().id);
    expect(port.commands.last.attachment.revision, 4);
    expect(port.commands.every((c) => !c.attachment.hasSource()), isTrue);
  });

  test('closing while pending sends local CANCEL', () async {
    final port = _Port()
      ..respond = (command) async =>
          command.attachment.action == AttachmentAction.ATTACHMENT_CANCEL
          ? _reply(AttachmentReply(state: AttachmentState.ATTACHMENT_DENIED))
          : _reply(
              AttachmentReply(
                state: AttachmentState.ATTACHMENT_PENDING,
                requestId: command.commandId,
              ),
            );
    await expectLater(
      DeviceAttachments(
        port,
        'owner-1',
        _peer(),
      ).list(active: () => port.commands.isEmpty),
      throwsA(isA<AttachmentFailure>()),
    );
    expect(port.commands.map((c) => c.attachment.action), [
      AttachmentAction.ATTACHMENT_LIST,
      AttachmentAction.ATTACHMENT_CANCEL,
    ]);
    expect(
      port.commands.last.attachment.requestId,
      port.commands.first.commandId,
    );
  });

  test(
    'cards with expired source lifetime and non-read media are rejected',
    () async {
      final port = _Port()
        ..respond = (_) async => _reply(
          AttachmentReply(
            state: AttachmentState.ATTACHMENT_READY,
            cards: [_card(expires: 1)],
            leaseSeconds: 7,
          ),
        );
      await expectLater(
        DeviceAttachments(port, 'owner-1', _peer()).list(),
        throwsA(isA<AttachmentFailure>()),
      );
    },
  );

  test('transport only accepts content on explicit attachment POLL', () async {
    final binary = _ReplyBinary(
      _reply(
        AttachmentReply(
          state: AttachmentState.ATTACHMENT_READY,
          content: [1],
          leaseSeconds: 7,
        ),
      ),
    );
    await expectLater(
      binary.request(
        Command(
          version: protocolVersion,
          operation: Operation.DEVICE_ATTACHMENT,
          commandId: 'b' * 32,
          attachment: AttachmentCommand(
            action: AttachmentAction.ATTACHMENT_LIST,
          ),
        ),
      ),
      throwsFormatException,
    );
  });
}

class _ReplyBinary extends BinaryTransport {
  _ReplyBinary(this.reply);
  final Reply reply;
  @override
  Future<void> start() async {}
  @override
  Future<Uint8List> exchange(Uint8List body) async =>
      Uint8List.fromList(reply.writeToBuffer());
}
