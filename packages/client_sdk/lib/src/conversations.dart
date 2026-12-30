import 'dart:math';

import 'generated/local.pb.dart';
import 'transport.dart';

/// Owner-only IPC. Keep conversation requests independent of LocalSession's
/// task selection, history offset, and stale-reply handling.
class ConversationClient {
  ConversationClient(this.transport, this.owner);
  final LocalTransport transport;
  final String owner;
  final _random = Random.secure();

  String newId() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  Future<ConversationView> request(
    ConversationCommand command, {
    String? id,
  }) async {
    final reply = await transport.request(
      Command(
        version: protocolVersion,
        operation: Operation.CONVERSATION,
        commandId: id ?? newId(),
        conversation: command.deepCopy()..owner = owner,
      ),
    );
    if (reply.error.isNotEmpty) throw ChatFailure(reply.error);
    if (reply.version != protocolVersion ||
        !reply.hasConversation() ||
        reply.conversation.thread != command.thread ||
        reply.conversation.messages.length > 16) {
      throw const ChatFailure('服务未能确认此会话，请检查本机服务版本。');
    }
    return reply.conversation;
  }

  /// For groups, zero previews without marking messages. A positive value
  /// confirms the newest local row actually shown in the foreground. Omit
  /// it to keep legacy, local-only behavior.
  Future<ConversationView> read(
    String thread, {
    int before = 0,
    int? visibleThrough,
  }) => request(
    ConversationCommand(
      thread: thread,
      before: before,
      visibleThrough: visibleThrough,
    ),
  );

  Future<ConversationView> draft(String thread, String text) => request(
    ConversationCommand(
      action: ConversationAction.SAVE_DRAFT,
      thread: thread,
      text: text,
    ),
  );

  Future<ConversationView> send(
    String thread,
    String text, {
    String target = '',
    required String id,
    FactSelection? facts,
  }) => request(
    ConversationCommand(
      action: ConversationAction.SEND_CHAT,
      thread: thread,
      text: text,
      target: target,
      factSelection: facts,
    ),
    id: id,
  );
}

class ChatFailure implements Exception {
  const ChatFailure(this.message);
  final String message;
}
