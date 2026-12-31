import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents/settings/attachments.dart';

class _AttachmentPort implements LocalTransport {
  final commands = <Command>[];
  Completer<Reply>? blocked;
  String filename = 'note.txt';
  bool image = false;
  List<AttachmentAction> get actions =>
      commands.map((c) => c.attachment.action).toList();
  final expires = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 300;
  @override
  Future<void> start() async {}
  @override
  Future<Reply> request(Command command) async {
    commands.add(command);
    final waiter = blocked;
    blocked = null;
    if (waiter != null) return waiter.future;
    final card = AttachmentCard(
      id: 'a' * 32,
      revision: 1,
      name: filename,
      mediaType: image ? 'image/png' : 'text/plain',
      bytes: image ? 9216 : 5,
      expires: expires,
      kind: AccessKind.ACCESS_READ,
    );
    final action = command.attachment.action;
    final reply = switch (action) {
      AttachmentAction.ATTACHMENT_OUTBOX ||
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
      AttachmentAction.ATTACHMENT_WITHDRAW => AttachmentReply(
        state: AttachmentState.ATTACHMENT_READY,
      ),
      _ => AttachmentReply(state: AttachmentState.ATTACHMENT_DENIED),
    };
    return Reply(version: protocolVersion, attachment: reply);
  }
}

Widget _panel(
  _AttachmentPort transport,
  ValueNotifier<AttachmentAvailability> connection, {
  bool canShare = true,
  String owner = 'account-1',
  String pin = 'b',
  double width = 375,
}) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topCenter,
      child: SizedBox(
        width: width,
        child: DeviceAttachmentsPanel(
          transport: transport,
          owner: owner,
          peer: AccountDevice(
            id: 'device-1',
            hostId: pin * 64,
            name: '第二台 Mac',
            platform: 'macOS',
          ),
          availability: () => connection.value,
          ownerState: connection,
          canShare: canShare,
        ),
      ),
    ),
  ),
);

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

  testWidgets(
    'Mac can inspect its local receipts and withdraw without querying an offline peer',
    (tester) async {
      final port = _AttachmentPort();
      final connection = ValueNotifier(AttachmentAvailability.offline);
      await tester.pumpWidget(_panel(port, connection));
      await tester.pumpAndSettle();
      expect(port.actions, [AttachmentAction.ATTACHMENT_OUTBOX]);
      expect(find.textContaining('对方离线'), findsOneWidget);
      expect(find.text('note.txt'), findsOneWidget);
      expect(find.text('打开预览'), findsNothing);
      await tester.tap(find.text('附件'));
      await tester.pumpAndSettle();
      expect(port.commands, hasLength(1));
      await tester.tap(find.text('撤回'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('撤回附件'));
      await tester.pumpAndSettle();
      expect(port.actions, [
        AttachmentAction.ATTACHMENT_OUTBOX,
        AttachmentAction.ATTACHMENT_WITHDRAW,
      ]);
      expect(find.text('note.txt'), findsNothing);
      expect(find.text('没有可用附件。'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'controller transitions clear pending reads and recover after a peer comes online',
    (tester) async {
      final port = _AttachmentPort();
      final pending = Completer<Reply>();
      port.blocked = pending;
      final connection = ValueNotifier(AttachmentAvailability.online);
      await tester.pumpWidget(_panel(port, connection, canShare: false));
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      connection.value = AttachmentAvailability.offline;
      await tester.pumpAndSettle();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('已发出'), findsNothing);
      await tester.tap(find.byTooltip('刷新附件'));
      await tester.pumpAndSettle();
      expect(port.actions, [AttachmentAction.ATTACHMENT_LIST]);
      connection.value = AttachmentAvailability.online;
      await tester.pumpAndSettle();
      expect(find.text('note.txt'), findsOneWidget);
      pending.completeError(const AttachmentFailure('迟到的错误'));
      await tester.pumpAndSettle();
      expect(find.textContaining('迟到的错误'), findsNothing);
      expect(port.actions, [
        AttachmentAction.ATTACHMENT_LIST,
        AttachmentAction.ATTACHMENT_LIST,
      ]);
    },
  );

  testWidgets(
    'pausing a busy panel clears it, resumes exactly once, ignores stale replies',
    (tester) async {
      final port = _AttachmentPort();
      final pending = Completer<Reply>();
      port.blocked = pending;
      final connection = ValueNotifier(AttachmentAvailability.online);
      await tester.pumpWidget(_panel(port, connection));
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('note.txt'), findsOneWidget);
      pending.completeError(const AttachmentFailure('迟到的错误'));
      await tester.pumpAndSettle();
      expect(find.textContaining('迟到的错误'), findsNothing);
      expect(port.commands, hasLength(2));
      await tester.tap(find.byTooltip('刷新附件'));
      await tester.pumpAndSettle();
      expect(port.commands, hasLength(3));
    },
  );

  testWidgets(
    'unavailable directory and invalid device identity clear previews without new requests',
    (tester) async {
      final port = _AttachmentPort();
      final connection = ValueNotifier(AttachmentAvailability.online);
      await tester.pumpWidget(_panel(port, connection));
      await tester.pumpAndSettle();
      await tester.tap(find.text('打开预览'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FilledButton).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.text('hello'), findsOneWidget);
      final count = port.commands.length;
      connection.value = AttachmentAvailability.directoryUnavailable;
      await tester.pumpAndSettle();
      expect(find.text('note.txt'), findsNothing);
      expect(find.text('hello'), findsNothing);
      expect(find.textContaining('设备目录暂不可用'), findsOneWidget);
      connection.value = AttachmentAvailability.identityChanged;
      await tester.pumpAndSettle();
      expect(find.textContaining('第二台 Mac'), findsNothing);
      expect(find.textContaining('设备身份已变化'), findsOneWidget);
      await tester.pump(const Duration(seconds: 14));
      expect(port.commands, hasLength(count));
    },
  );

  testWidgets(
    'changed accounts and pins discard unfinished results and start a fresh client',
    (tester) async {
      final port = _AttachmentPort();
      final connection = ValueNotifier(AttachmentAvailability.online);
      final old = Completer<Reply>();
      port.blocked = old;
      await tester.pumpWidget(_panel(port, connection));
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      port.filename = '新账户.txt';
      await tester.pumpWidget(_panel(port, connection, owner: 'account-2'));
      await tester.pumpAndSettle();
      expect(find.text('新账户.txt'), findsOneWidget);
      expect(port.commands.last.attachment.owner, 'account-2');
      port.filename = '新设备.txt';
      await tester.pumpWidget(
        _panel(port, connection, owner: 'account-2', pin: 'c'),
      );
      await tester.pumpAndSettle();
      old.completeError(const AttachmentFailure('上次请求'));
      await tester.pumpAndSettle();
      expect(find.text('新设备.txt'), findsOneWidget);
      expect(find.text('新账户.txt'), findsNothing);
      expect(find.textContaining('上次请求'), findsNothing);
      expect(port.commands.last.attachment.hostId, 'c' * 64);
    },
  );

  testWidgets('read confirmation cannot cross a directory interruption', (
    tester,
  ) async {
    final port = _AttachmentPort();
    final connection = ValueNotifier(AttachmentAvailability.online);
    await tester.pumpWidget(_panel(port, connection));
    await tester.pumpAndSettle();
    await tester.tap(find.text('打开预览'));
    await tester.pumpAndSettle();
    connection.value = AttachmentAvailability.directoryUnavailable;
    await tester.pumpAndSettle();
    expect(find.textContaining('note.txt'), findsNothing);
    expect(find.text('打开只读预览？'), findsNothing);
    connection.value = AttachmentAvailability.online;
    await tester.pumpAndSettle();
    expect(port.actions, [
      AttachmentAction.ATTACHMENT_LIST,
      AttachmentAction.ATTACHMENT_LIST,
    ]);
    expect(find.text('hello'), findsNothing);
  });
  testWidgets(
    '402pt and smaller sheets keep image details on one line without duplicating the device name',
    (tester) async {
      // The default test font renders even spaces as full-width squares.
      final font = Platform.environment['OA_TEST_FONT'];
      if (font != null) {
        await tester.runAsync(
          () =>
              (FontLoader('Roboto')..addFont(
                    File(font).readAsBytes().then(ByteData.sublistView),
                  ))
                  .load(),
        );
      }
      final port = _AttachmentPort()
        ..image = true
        ..filename = '预览.png';
      final connection = ValueNotifier(AttachmentAvailability.online);
      for (final width in [354.0, 306.0, 274.0]) {
        await tester.pumpWidget(_panel(port, connection, width: width));
        await tester.pumpAndSettle();
        expect(find.text('第二台 Mac'), findsOneWidget);
        final line = find.textContaining('PNG · 9 KiB · ');
        expect(line, findsOneWidget);
        expect(tester.widget<Text>(line).data, endsWith(' 到期'));
        final metadata = tester.renderObject<RenderParagraph>(line);
        final baseline = metadata
            .getBoxesForSelection(
              TextSelection(
                baseOffset: 0,
                extentOffset: tester.widget<Text>(line).data!.length,
              ),
            )
            .map((box) => box.top.round())
            .toSet();
        expect(
          baseline.length,
          lessThanOrEqualTo(font == null ? 2 : 1),
          reason: '$width pt sheet',
        );
        expect(tester.takeException(), isNull);
      }
    },
  );
}
