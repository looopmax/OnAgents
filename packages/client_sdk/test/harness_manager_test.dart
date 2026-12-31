import 'dart:typed_data';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:test/test.dart';

class _Port extends BinaryTransport {
  final sent = <Command>[];
  late Reply Function(Command) answer;
  @override
  Future<void> start() async {}
  @override
  Future<Uint8List> exchange(Uint8List body) async {
    final cmd = Command.fromBuffer(body);
    sent.add(cmd);
    return answer(cmd).writeToBuffer();
  }
}

HarnessDirectory catalog({String receipt = '', String grant = ''}) =>
    HarnessDirectory(
      state: HarnessState.HARNESS_READY,
      revision: 4,
      seconds: grant.isEmpty ? 0 : 240,
      grant: grant,
      requestId: receipt,
      entries: [
        HarnessEntry(
          id: 'onagents',
          enabled: true,
          available: true,
          service: AcpService(name: 'onagents-harness', protocolVersion: 1),
        ),
      ],
    );

Reply result(HarnessDirectory directory) =>
    Reply(version: protocolVersion, harness: directory);

void main() {
  late _Port port;
  late HarnessManager local, remote;
  setUp(() {
    port = _Port();
    local = HarnessManager(port, 'account');
    remote = HarnessManager(
      port,
      'account',
      peer: AccountDevice(id: 'peer', hostId: 'a' * 64),
    );
  });
  test(
    'remote creation sends one write followed by receipt-only polling',
    () async {
      port.answer = (cmd) => result(
        port.sent.length == 1
            ? HarnessDirectory(
                state: HarnessState.HARNESS_PENDING,
                requestId: cmd.commandId,
              )
            : catalog(receipt: cmd.harness.requestId, grant: 'token'),
      );
      final saved = await remote.perform(
        HarnessAction.HARNESS_CREATE_AGENT,
        previous: catalog(grant: 'token'),
        harnessId: 'onagents',
        name: '编辑',
      );
      expect(saved.seconds, inInclusiveRange(1, 240));
      final [write, poll] = port.sent;
      expect(write.harness.grant, 'token');
      expect(write.harness.revision, 4);
      expect(
        poll.harness,
        HarnessCommand(
          owner: 'account',
          deviceId: 'peer',
          hostId: 'a' * 64,
          action: HarnessAction.HARNESS_POLL,
          requestId: write.commandId,
        ),
      );
      expect(poll.commandId, isNot(write.commandId));
    },
  );
  test('local async probes cannot replay their executable selection', () async {
    port.answer = (cmd) => result(
      port.sent.length == 1
          ? HarnessDirectory(
              state: HarnessState.HARNESS_PENDING,
              requestId: cmd.commandId,
            )
          : catalog(receipt: cmd.harness.requestId),
    );
    await local.perform(
      HarnessAction.HARNESS_MOUNT,
      previous: catalog(),
      harnessId: 'kimi',
    );
    expect(port.sent.last.harness.action, HarnessAction.HARNESS_POLL);
    expect(port.sent.last.harness.harnessId, isEmpty);
    expect(port.sent.last.harness.requestId, port.sent.first.commandId);
  });
  test(
    'remote probes, implicit grants and local grants fail before IPC',
    () async {
      for (final action in [
        HarnessAction.HARNESS_MOUNT,
        HarnessAction.HARNESS_PROBE,
        HarnessAction.HARNESS_PAUSE,
      ]) {
        await expectLater(
          remote.perform(action, previous: catalog(), harnessId: 'kimi'),
          throwsA(isA<HarnessFailure>()),
        );
      }
      await expectLater(
        local.perform(HarnessAction.HARNESS_GRANT),
        throwsA(isA<HarnessFailure>()),
      );
      expect(port.sent, isEmpty);
    },
  );
  test(
    'reject mismatched receipts, stale capabilities and mixed binary replies',
    () async {
      for (final bad in [
        (Command c) => catalog(receipt: 'other', grant: 'token'),
        (Command c) => catalog(receipt: c.commandId, grant: 'changed'),
        (Command c) =>
            catalog(receipt: c.commandId, grant: 'token')
              ..installable.add('kimi'),
        (Command c) =>
            catalog(receipt: c.commandId, grant: 'token')..seconds = 301,
        (Command c) =>
            catalog(receipt: c.commandId, grant: 'token')
              ..entries.add(HarnessEntry(id: 'onagents')),
      ]) {
        port.answer = (c) => result(bad(c));
        await expectLater(
          remote.perform(
            HarnessAction.HARNESS_PAUSE,
            previous: catalog(grant: 'token'),
            harnessId: 'kimi',
          ),
          throwsA(isA<HarnessFailure>()),
        );
      }
      port.answer = (_) => result(catalog())..snapshot = Snapshot();
      await expectLater(
        local.perform(HarnessAction.HARNESS_LIST),
        throwsFormatException,
      );
      port.answer = (_) => result(catalog());
      await expectLater(
        port.request(
          Command(version: protocolVersion, operation: Operation.SYNC),
        ),
        throwsFormatException,
      );
    },
  );
  test(
    'closing a sheet stops polling without issuing another mutation',
    () async {
      port.answer = (c) => result(
        HarnessDirectory(
          state: HarnessState.HARNESS_PENDING,
          requestId: c.commandId,
        ),
      );
      await expectLater(
        remote.perform(
          HarnessAction.HARNESS_LIST,
          active: () => port.sent.isEmpty,
        ),
        throwsA(isA<HarnessFailure>()),
      );
      expect(port.sent, hasLength(1));
    },
  );
}
