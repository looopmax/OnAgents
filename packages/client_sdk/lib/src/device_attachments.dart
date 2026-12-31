import 'dart:async';
import 'dart:math';

import 'generated/local.pb.dart';
import 'scoped_tool_access.dart';
import 'transport.dart';

class AttachmentFailure implements Exception {
  const AttachmentFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Receipts and previews exchanged with one pinned account device.
class DeviceAttachments {
  DeviceAttachments(this.transport, this.owner, this.peer);

  final LocalTransport transport;
  final String owner;
  final AccountDevice peer;
  final Random _random = Random.secure();
  static const _pollEvery = Duration(milliseconds: 350);
  static const _waitLimit = Duration(seconds: 20);
  static final Set<String> _openingSources = {};
  static final Set<String> _issuedCommandIds = {};

  String _id() {
    while (true) {
      final id = List.generate(
        16,
        (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      if (_issuedCommandIds.add(id)) return id;
    }
  }

  void _validatePeer() {
    if (owner.isEmpty ||
        peer.id.isEmpty ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(peer.hostId)) {
      throw const AttachmentFailure('设备身份已变化，请刷新设备目录。');
    }
  }

  Future<AttachmentReply> offer(
    ScopedToolClient client,
    String receiptId,
  ) async {
    _validatePeer();
    if (receiptId.isEmpty || (!client.isTask && client.owner != owner)) {
      throw const AttachmentFailure('来源回执或所属账号无效。');
    }
    final source = ToolAccessCommand(
      receipt: receiptId,
      revision: client.revision,
      owner: client.isTask ? '' : client.owner,
      agentId: client.isTask ? '' : client.agentId,
      taskId: client.isTask ? client.taskId : 0,
    );
    final reply = await _send(
      AttachmentCommand(
        owner: owner,
        deviceId: peer.id,
        hostId: peer.hostId,
        action: AttachmentAction.ATTACHMENT_OFFER,
        source: source,
      ),
    );
    return _completed(reply, allowContent: false);
  }

  Future<AttachmentReply> outbox() async {
    _validatePeer();
    return _completed(
      await _send(
        AttachmentCommand(
          owner: owner,
          deviceId: peer.id,
          hostId: peer.hostId,
          action: AttachmentAction.ATTACHMENT_OUTBOX,
        ),
      ),
      allowContent: false,
    );
  }

  Future<AttachmentReply> withdraw(AttachmentCard card) async {
    _validatePeer();
    if (!_validCard(card, requireLive: false)) {
      throw const AttachmentFailure('附件卡片无效。');
    }
    return _completed(
      await _send(
        AttachmentCommand(
          owner: owner,
          deviceId: peer.id,
          hostId: peer.hostId,
          action: AttachmentAction.ATTACHMENT_WITHDRAW,
          id: card.id,
          revision: card.revision,
        ),
      ),
      allowContent: false,
    );
  }

  Future<AttachmentReply> list({bool Function()? active}) async {
    _validatePeer();
    return _start(AttachmentAction.ATTACHMENT_LIST, active: active);
  }

  Future<AttachmentReply> open(
    AttachmentCard card, {
    bool Function()? active,
  }) async {
    _validatePeer();
    _validateCard(card);
    final source = '$owner:${peer.id}:${peer.hostId}';
    if (!_openingSources.add(source)) {
      throw const AttachmentFailure('此设备已有一个附件请求正在处理。');
    }
    try {
      return await _start(
        AttachmentAction.ATTACHMENT_OPEN,
        card: card,
        active: active,
      );
    } finally {
      _openingSources.remove(source);
    }
  }

  Future<AttachmentReply> _start(
    AttachmentAction action, {
    AttachmentCard? card,
    bool Function()? active,
  }) async {
    final watch = Stopwatch()..start();
    var requestId = '';
    var poll = false;
    while (true) {
      if (active != null && !active()) {
        if (requestId.isNotEmpty) await _cancel(requestId);
        throw const AttachmentFailure('请求已取消。');
      }
      final command = AttachmentCommand(
        owner: owner,
        deviceId: peer.id,
        hostId: peer.hostId,
        action: poll ? AttachmentAction.ATTACHMENT_POLL : action,
        requestId: poll ? requestId : '',
        id: !poll && card != null ? card.id : '',
        revision: !poll && card != null ? card.revision : 0,
      );
      final commandId = _id();
      final reply = await _send(command, commandId: commandId);
      if (watch.elapsed >= _waitLimit || (active != null && !active())) {
        final pendingRequest = requestId.isNotEmpty
            ? requestId
            : reply.requestId;
        if (pendingRequest.isNotEmpty) await _cancel(pendingRequest);
        throw AttachmentFailure(
          watch.elapsed >= _waitLimit ? '附件请求超时。' : '请求已取消。',
        );
      }
      if (reply.state != AttachmentState.ATTACHMENT_PENDING) {
        return _completed(
          reply,
          expectedCard: action == AttachmentAction.ATTACHMENT_OPEN
              ? card
              : null,
          allowContent: action == AttachmentAction.ATTACHMENT_OPEN && poll,
          requireLease: true,
        );
      }
      if (reply.requestId.isEmpty ||
          (!poll && reply.requestId != commandId) ||
          (poll && reply.requestId != requestId)) {
        throw const AttachmentFailure('附件请求编号不匹配。');
      }
      requestId = reply.requestId;
      poll = true;
      if (watch.elapsed >= _waitLimit) {
        await _cancel(requestId);
        throw const AttachmentFailure('附件请求超时。');
      }
      await Future<void>.delayed(_pollEvery);
    }
  }

  Future<void> _cancel(String requestId) async {
    try {
      await _send(
        AttachmentCommand(
          owner: owner,
          deviceId: peer.id,
          hostId: peer.hostId,
          action: AttachmentAction.ATTACHMENT_CANCEL,
          requestId: requestId,
        ),
      );
    } catch (_) {
      // Cancellation is best effort. The short service lease still bounds it.
    }
  }

  Future<AttachmentReply> _send(
    AttachmentCommand attachment, {
    String? commandId,
  }) async {
    final command = Command(
      version: protocolVersion,
      operation: Operation.DEVICE_ATTACHMENT,
      commandId: commandId ?? _id(),
      attachment: attachment,
    );
    final reply = await transport.request(command);
    if (reply.error.isNotEmpty) throw AttachmentFailure(reply.error);
    if (reply.version != protocolVersion || !reply.hasAttachment()) {
      throw const AttachmentFailure('附件服务响应无效，请刷新设备。');
    }
    return reply.attachment;
  }

  AttachmentReply _completed(
    AttachmentReply reply, {
    AttachmentCard? expectedCard,
    required bool allowContent,
    bool requireLease = false,
  }) {
    if (reply.state != AttachmentState.ATTACHMENT_READY ||
        (!allowContent && reply.content.isNotEmpty) ||
        reply.content.length > 64 * 1024 ||
        (requireLease &&
            (reply.leaseSeconds == 0 || reply.leaseSeconds > 12)) ||
        reply.cards.length > 64 ||
        reply.cards.any(
          (card) => !_validCard(
            card,
            requireLive: expectedCard != null || requireLease,
          ),
        ) ||
        (expectedCard != null &&
            (reply.cards.length != 1 ||
                !_sameCard(reply.cards.single, expectedCard) ||
                reply.content.length != expectedCard.bytes))) {
      throw const AttachmentFailure('附件版本已变化或预览租约无效，请刷新重试。');
    }
    return reply;
  }

  void _validateCard(AttachmentCard card) {
    if (!_validCard(card)) throw const AttachmentFailure('附件卡片已过期或无效。');
  }

  bool _validCard(AttachmentCard card, {bool requireLive = true}) =>
      RegExp(r'^[0-9a-f]{32}$').hasMatch(card.id) &&
      card.revision > 0 &&
      card.name.isNotEmpty &&
      !card.name.contains('/') &&
      !card.name.contains('\\') &&
      !card.name.contains('://') &&
      card.bytes <= 64 * 1024 &&
      const {
        AccessKind.ACCESS_READ,
        AccessKind.ACCESS_COUNT,
        AccessKind.ACCESS_SORT,
        AccessKind.ACCESS_WEB,
      }.contains(card.kind) &&
      (!requireLive ||
          card.expires > DateTime.now().millisecondsSinceEpoch ~/ 1000) &&
      (card.mediaType == 'text/plain' ||
          card.mediaType == 'image/png' ||
          card.mediaType == 'image/jpeg');

  bool _sameCard(AttachmentCard a, AttachmentCard b) =>
      a.id == b.id &&
      a.revision == b.revision &&
      a.name == b.name &&
      a.mediaType == b.mediaType &&
      a.bytes == b.bytes &&
      a.expires == b.expires &&
      a.kind == b.kind;
}
