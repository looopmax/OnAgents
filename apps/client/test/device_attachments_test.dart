import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents/settings/attachments.dart';

class _AttachmentPort implements LocalTransport {
  final commands = <Command>[];
  final expires = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 300;
  @override
  Future<void> start() async {}
  @override
  Future<Reply> request(Command command) async {
    commands.add(command);
    final card = AttachmentCard(
      id: 'a' * 32,
      revision: 1,
      name: 'note.txt',
      mediaType: 'text/plain',
      bytes: 5,
      expires: expires,
      kind: AccessKind.ACCESS_READ,
    );
    final action = command.attachment.action;
    final reply = switch (action) {
      AttachmentAction.ATTACHMENT_LIST => AttachmentReply(
        state: AttachmentState.ATTACHMENT_READY,
        cards: [card],
        leaseSeconds: 12,
      ),
      AttachmentAction.ATTACHMENT_OPEN => AttachmentReply(
        state: AttachmentState.ATTACHMENT_PENDING,
        requestId: command.commandId,
      ),
      AttachmentAction.ATTACHMENT_POLL => AttachmentReply(
        state: AttachmentState.ATTACHMENT_READY,
        cards: [card],
        content: [104, 101, 108, 108, 111],
        leaseSeconds: 8,
      ),
      _ => AttachmentReply(state: AttachmentState.ATTACHMENT_DENIED),
    };
    return Reply(version: protocolVersion, attachment: reply);
  }
}

void main() {
  testWidgets('attachment list shows metadata until an explicit open', (
    tester,
  ) async {
    final port = _AttachmentPort();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DeviceAttachmentsPanel(
            transport: port,
            owner: 'account-1',
            peer: AccountDevice(
              id: 'device-1',
              hostId: 'b' * 64,
              name: 'Second Mac',
              platform: 'macOS',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Second Mac'), findsOneWidget);
    expect(find.text('note.txt'), findsOneWidget);
    expect(find.textContaining('文本 · 5 B ·'), findsOneWidget);
    expect(find.textContaining('ACCESS_READ'), findsNothing);
    expect(find.textContaining('DateTime'), findsNothing);
    expect(find.text('hello'), findsNothing);
    await tester.tap(find.text('打开预览'));
    await tester.pumpAndSettle();
    expect(find.text('打开只读预览？'), findsOneWidget);
    expect(find.textContaining('查看或复制后无法收回'), findsOneWidget);
    await tester.tap(find.byType(FilledButton).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(
      port.commands.map((c) => c.attachment.action),
      containsAllInOrder([
        AttachmentAction.ATTACHMENT_LIST,
        AttachmentAction.ATTACHMENT_OPEN,
        AttachmentAction.ATTACHMENT_POLL,
      ]),
    );
    expect(find.text('hello'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pump();
    expect(find.text('hello'), findsNothing);
  });
}
