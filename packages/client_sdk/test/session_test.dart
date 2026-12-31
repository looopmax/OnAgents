import 'dart:async';
import 'dart:typed_data';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:test/test.dart';

class _MemoryPort extends BinaryTransport {
  final List<Command> commands = [];
  int starts = 0;
  bool unavailable = false;
  Uint8List? response;
  Completer<Uint8List>? pending;
  bool loseReceipt = false;

  @override
  Future<Uint8List> exchange(Uint8List body) async {
    final command = Command.fromBuffer(body);
    commands.add(command);
    if (unavailable) throw const HarnessUnavailable();
    if (loseReceipt && command.operation != Operation.SYNC) {
      throw const FormatException();
    }
    if (pending != null) return pending!.future;
    return response ??
        Reply(version: protocolVersion, snapshot: Snapshot()).writeToBuffer();
  }

  @override
  Future<void> start() async {
    starts++;
    unavailable = false;
  }
}

void main() {
  test('only a local GGUF import carries the ephemeral file grant', () async {
    final port = _MemoryPort();
    final session = LocalSession(port);
    addTearDown(session.dispose);
    await session.connect();
    const path = '/synthetic/model.gguf';
    final grant = Uint8List(16 * 1024)..first = 7;
    for (final op in [
      Operation.SYNC,
      Operation.DOWNLOAD_MODEL,
      Operation.START,
    ]) {
      await expectLater(
        session.submit(op, text: path, modelBookmark: grant),
        throwsArgumentError,
      );
    }
    await expectLater(
      session.submit(
        Operation.IMPORT_MODEL,
        text: path,
        modelBookmark: Uint8List(grant.length + 1),
      ),
      throwsArgumentError,
    );
    await expectLater(
      session.submit(Operation.IMPORT_MODEL, modelBookmark: grant),
      throwsArgumentError,
    );
    expect(port.commands, hasLength(1));
    expect(
      await session.submit(
        Operation.IMPORT_MODEL,
        text: path,
        modelBookmark: grant,
      ),
      isTrue,
    );
    expect(port.commands.last.text, path);
    expect(port.commands.last.modelBookmark, grant);
    await session.refresh();
    expect(port.commands.last.operation, Operation.SYNC);
    expect(port.commands.last.hasModelBookmark(), isFalse);
    expect(await session.submit(Operation.IMPORT_MODEL, text: path), isTrue);
    expect(port.commands.last.hasModelBookmark(), isFalse);
  });

  test('local search rejects a mismatched scope, cursor or original', () async {
    final port = _MemoryPort();
    final client = ConversationClient(port, 'owner');
    final query = ChatSearch(
      text: '回顾',
      thread: 'agent/a',
      deviceId: 'local',
      author: 'a',
      source: 4,
      since: 10,
      until: 20,
    );
    final hit = ChatSearchHit(
      thread: 'agent/a',
      deviceId: 'local',
      message: ChatMessage(sequence: 4, text: '回顾', author: 'a', created: 15),
    );
    void returns(ChatSearchHit value, {int before = 0}) {
      port.response = Reply(
        version: protocolVersion,
        conversation: ConversationView(
          supportsSearch: true,
          searchResults: ChatSearchResults(hits: [value], before: before),
        ),
      ).writeToBuffer();
    }

    returns(hit);
    expect((await client.search(query)).hits.single, hit);
    final sent = port.commands.single.conversation;
    expect(sent.owner, 'owner');
    expect(sent.thread, isEmpty);
    expect(sent.search, query);
    for (final bad in [
      hit.deepCopy()..thread = 'group/a',
      hit.deepCopy()..deviceId = 'stale',
      hit.deepCopy()..message.author = 'b',
      hit.deepCopy()..message.created = 20,
      hit.deepCopy()..message.sequence = 5,
      hit.deepCopy()..message.state = ChatState.REPLY_FAILED,
      hit.deepCopy()..truncated = true,
      hit.deepCopy()..related = true,
    ]) {
      returns(bad);
      await expectLater(client.search(query), throwsA(isA<ChatFailure>()));
    }
    returns(hit, before: 9);
    await expectLater(client.search(query), throwsA(isA<ChatFailure>()));
    await expectLater(
      client.search(ChatSearch(text: '回顾', before: 9)),
      throwsA(isA<ChatFailure>()),
    );
  });
  test(
    'direct actions use the displayed profile, generation and revision only',
    () async {
      final port = _MemoryPort();
      final session = LocalSession(port);
      addTearDown(session.dispose);
      await session.connect();
      final row = Delivery(id: 'opaque', revision: 4);
      final d = HostDirectory(
        change: 'seen',
        collaboration: Collaboration(entries: [row]),
      );
      expect(
        await session.collaborate(
          d,
          CollaborationAction.SHARE_RESULT,
          delivery: row,
        ),
        isFalse,
      );
      port.response = Reply(
        version: protocolVersion,
        snapshot: Snapshot(hosts: d.deepCopy()..change = 'newer'),
      ).writeToBuffer();
      await session.refresh();
      expect(
        await session.collaborate(
          d,
          CollaborationAction.SHARE_RESULT,
          delivery: row,
        ),
        isTrue,
      );
      final sent = port.commands.last;
      expect(sent.hosts.expectedChange, 'seen');
      expect(sent.hosts.collaboration.id, 'opaque');
      expect(sent.hosts.collaboration.revision, 4);
      expect(sent.hosts.action, HostAction.COLLABORATE);
      expect(sent.paths, isEmpty);
      expect(sent.hasMember(), isFalse);
      expect(sent.text, isEmpty);
      expect(await session.readDelivery(d, row), isNull);
      expect(port.commands.last.hosts.collaboration.hasRevision(), isFalse);
      d.collaboration.detail = DeliveryDetail(delivery: row, text: '内容');
      d.collaboration.activeId = 'direct';
      port.response = Reply(
        version: protocolVersion,
        snapshot: Snapshot(hosts: d),
      ).writeToBuffer();
      expect((await session.readDelivery(d, row))!.text, '内容');
      expect(session.working, isTrue);
    },
  );

  final sync = Command(
    version: protocolVersion,
    operation: Operation.SYNC,
    taskId: 0,
    offset: 0,
  );
  test('membership is optional and bound to the displayed directory', () async {
    final port = _MemoryPort();
    final session = LocalSession(port);
    addTearDown(session.dispose);
    await session.connect();
    final previous = HostDirectory(change: 'earlier');
    expect(
      await session.manageHosts(previous, HostAction.CREATE_INVITE),
      isFalse,
    );
    expect(port.commands, [sync]);
    port.response = Reply(
      version: protocolVersion,
      snapshot: Snapshot(hosts: HostDirectory(change: 'later')),
    ).writeToBuffer();
    await session.refresh();
    expect(
      await session.manageHosts(HostDirectory(), HostAction.CREATE_INVITE),
      isFalse,
    );
    expect(
      await session.manageHosts(
        previous,
        HostAction.REVOKE_HOST,
        hostId: 'selected',
      ),
      isTrue,
    );
    final sent = port.commands.last;
    expect(sent.operation, Operation.MANAGE_HOSTS);
    expect(sent.hosts.expectedChange, 'earlier');
    expect(sent.hosts.hostId, 'selected');
    expect(sent.hosts.invitation, isEmpty);
    expect(sent.hosts.address, isEmpty);
    expect(sent.hasMember(), isFalse);
    expect(sent.text, isEmpty);
    expect(sent.paths, isEmpty);
    expect(sent.hasTeam(), isFalse);
    expect(sent.hasUiEvent(), isFalse);
    expect(
      await session.manageHosts(
        session.view!.hosts,
        HostAction.UPDATE_ROUTE,
        address: '192.168.1.2',
      ),
      isTrue,
    );
    expect(port.commands.last.hosts.address, '192.168.1.2');
    expect(port.commands.last.hosts.invitation, isEmpty);
    expect(port.commands.last.hosts.expectedChange, 'later');
  });

  test('the SDK is usable from a Dart VM with just a byte exchange', () async {
    final port = _MemoryPort()..unavailable = true;
    final session = LocalSession(port);
    addTearDown(session.dispose);
    final connected = session.changes.firstWhere((_) => session.online);
    await Future.wait([session.connect(), session.connect()]);
    await connected;
    expect(port.starts, 1);
    expect(port.commands, [sync, sync]);
    expect(session.online, isTrue);
    final target = Task(row: TaskRow(id: 41, revision: 7));
    final event = UiEvent(version: 1, action: 1, surfaceId: '1-41-5');
    expect(
      await session.submit(
        Operation.SUBMIT_INPUT,
        target: target,
        uiEvent: event,
      ),
      isTrue,
    );
    final command = port.commands.last;
    expect(command.uiEvent, event);
    expect(command.commandId, matches(RegExp(r'^[a-f0-9]{32}$')));
    expect(command.taskId, 41);
    expect(command.revision, 7);
    expect(command.operation, Operation.SUBMIT_INPUT);
  });

  test(
    'mismatched, empty or contradictory replies never acknowledge a command',
    () async {
      final port = _MemoryPort();
      for (final bytes in [
        Uint8List(0),
        Uint8List.fromList([0x80]),
        Uint8List(maxReplyBytes + 1),
        Reply(
          version: protocolVersion + 1,
          snapshot: Snapshot(),
        ).writeToBuffer(),
        Reply(version: protocolVersion).writeToBuffer(),
        Reply(version: protocolVersion, stopping: true).writeToBuffer(),
        Reply(
          version: protocolVersion,
          error: 'error',
          snapshot: Snapshot(),
        ).writeToBuffer(),
      ]) {
        port.response = bytes;
        await expectLater(port.request(sync), throwsFormatException);
      }
      final before = port.commands.length;
      await expectLater(
        port.request(Command(version: 3, text: 'x' * maxCommandBytes)),
        throwsFormatException,
      );
      expect(port.commands, hasLength(before));
    },
  );

  test(
    'host inspection only accepts a dedicated reply for the selected device',
    () async {
      final port = _MemoryPort();
      final inspect = HostInspector(port, 'owner');
      final peer = AccountDevice(id: 'expected', hostId: 'certificate');
      final report = InspectionResult(
        deviceId: 'expected',
        state: InspectionState.INSPECTION_READY,
        report: HostReport(defaultModel: 'verified'),
        freshSeconds: 30,
      );
      final reply = Reply(version: protocolVersion, inspection: report);
      port.response = reply.writeToBuffer();
      final result = await inspect.perform(
        peer,
        InspectionAction.CHECK_HOST_STATUS,
      );
      expect(result, report);
      expect(port.commands.single.hasConversation(), isFalse);
      expect(port.commands.single.inspection.hostId, 'certificate');
      await expectLater(port.request(sync), throwsFormatException);
      await expectLater(
        inspect.perform(peer, InspectionAction.REQUEST_HOST_STATUS),
        throwsA(isA<InspectionFailure>()),
      );
      for (final invalid in [
        report.deepCopy()..deviceId = 'other',
        report.deepCopy()..freshSeconds = 31,
        report.deepCopy()..state = InspectionState.INSPECTION_DENIED,
        report.deepCopy()..clearReport(),
      ]) {
        port.response = Reply(
          version: protocolVersion,
          inspection: invalid,
        ).writeToBuffer();
        await expectLater(
          inspect.perform(peer, InspectionAction.CHECK_HOST_STATUS),
          throwsA(isA<InspectionFailure>()),
        );
      }
      port.response = (reply..snapshot = Snapshot()).writeToBuffer();
      await expectLater(
        inspect.perform(peer, InspectionAction.CHECK_HOST_STATUS),
        throwsFormatException,
      );
    },
  );

  test('a legacy listener is detected only by a read-only probe', () async {
    for (final version in [1, 2]) {
      final port = _MemoryPort()
        ..response = Reply(
          version: version,
          snapshot: Snapshot(),
        ).writeToBuffer();
      await expectLater(port.request(sync), throwsA(isA<LegacyHarness>()));
      await expectLater(
        port.request(
          Command(version: protocolVersion, operation: Operation.START),
        ),
        throwsFormatException,
      );
      expect(port.starts, 0);
    }
  });

  test('an unknown receipt causes reconnect by SYNC only', () async {
    final port = _MemoryPort()..loseReceipt = true;
    final session = LocalSession(port);
    addTearDown(session.dispose);
    await session.connect();
    expect(
      await session.submit(
        Operation.APPROVE,
        target: Task(row: TaskRow(id: 1, revision: 2)),
      ),
      isFalse,
    );
    expect(session.online, isFalse);
    await session.connect();
    expect(port.commands.map((c) => c.operation), [
      Operation.SYNC,
      Operation.APPROVE,
      Operation.SYNC,
    ]);
    expect(port.starts, 0);
  });

  test(
    'disposing a session invalidates a pending connection and closes changes',
    () async {
      final pending = Completer<Uint8List>();
      final port = _MemoryPort()..pending = pending;
      final session = LocalSession(port);
      final closed = session.changes.drain<void>();
      final opening = session.connect();
      session.dispose();
      pending.complete(
        Reply(version: protocolVersion, snapshot: Snapshot()).writeToBuffer(),
      );
      await opening;
      await closed;
      expect(session.view, isNull);
      expect(session.online, isFalse);
      await session.connect();
      expect(port.commands, hasLength(1));
    },
  );
}
