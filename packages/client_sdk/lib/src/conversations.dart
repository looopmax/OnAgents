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

  /// Search and source reads never pass through the thread-selection path.
  Future<ChatSearchResults> search(ChatSearch query) async {
    final view = await request(
      ConversationCommand(
        action: ConversationAction.SEARCH_CHAT,
        search: query,
      ),
    );
    final page = view.searchResults;
    final original = query.source != 0;
    final seen = <int>{};
    if (!view.supportsSearch ||
        !view.hasSearchResults() ||
        page.hits.length > (original ? 1 : 12) ||
        (original && page.before != 0) ||
        (query.before > 0 && page.before >= query.before) ||
        page.hits.any((hit) {
          final m = hit.message;
          return !hit.hasMessage() ||
              m.sequence == 0 ||
              !seen.add(m.sequence) ||
              m.state != ChatState.POSTED ||
              m.text.isEmpty ||
              ((hit.citationStamp.isNotEmpty || hit.citationText.isNotEmpty) &&
                  (!original ||
                      hit.citationStamp.length != 32 ||
                      hit.citationText.isEmpty ||
                      hit.citationText.runes.length > 640)) ||
              !RegExp(
                r'^(agent|remote|group)/[A-Za-z0-9_-]{1,64}$',
              ).hasMatch(hit.thread) ||
              (original && (hit.truncated || m.sequence != query.source)) ||
              (query.before != 0 && m.sequence >= query.before) ||
              (query.thread.isNotEmpty && hit.thread != query.thread) ||
              (query.deviceId.isNotEmpty && hit.deviceId != query.deviceId) ||
              (query.hasAuthor() && m.author != query.author) ||
              (query.since > m.created ||
                  (query.until > 0 && m.created >= query.until)) ||
              (hit.related && !query.related);
        })) {
      throw const ChatFailure('本机服务未能确认搜索范围，请重新搜索。');
    }
    return page;
  }

  /// For groups, zero previews without marking messages. A positive value
  /// confirms the newest local row actually shown in the foreground. Omit
  /// it to keep legacy, local-only behavior.
  Future<ConversationView> read(
    String thread, {
    int before = 0,
    int? visibleThrough,
    bool preserveSelection = false,
  }) => request(
    ConversationCommand(
      thread: thread,
      before: before,
      visibleThrough: visibleThrough,
      resumeEdit: preserveSelection ? ResumeEdit(operation: 'preview') : null,
    ),
  );

  Future<ConversationView> draft(String thread, String text, {String? base}) =>
      request(
        ConversationCommand(
          action: ConversationAction.SAVE_DRAFT,
          resumeDraftBase: base,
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
