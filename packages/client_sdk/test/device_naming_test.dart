import 'dart:typed_data';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:test/test.dart';

class _Port implements LocalTransport {
  final commands = <Command>[];
  void Function(Reply)? alter;
  @override
  Future<void> start() async {}

  @override
  Future<Reply> request(Command c) async {
    commands.add(c);
    final op = c.deviceName;
    final check = op.action == DeviceNameAction.CHECK_DEVICE_NAME;
    final reply = Reply(
      version: protocolVersion,
      deviceName: DeviceNameResult(
        requestId: check ? op.requestId : c.commandId,
        deviceId: op.deviceId,
        state: check
            ? DeviceNameState.NAME_READY
            : DeviceNameState.NAME_PENDING,
        name: check ? '书房' : '',
        revision: check ? 9 : 0,
      ),
    );
    alter?.call(reply);
    return reply;
  }
}

class _BinaryPort extends BinaryTransport {
  _BinaryPort(this.reply);
  final Reply reply;

  @override
  Future<void> start() async {}

  @override
  Future<Uint8List> exchange(Uint8List body) async => reply.writeToBuffer();
}

void main() {
  test(
    'binary device name replies belong only to DEVICE_NAME and cannot mix payloads',
    () async {
      final reply = Reply(
        version: protocolVersion,
        deviceName: DeviceNameResult(
          deviceId: 'peer',
          requestId: 'request',
          state: DeviceNameState.NAME_PENDING,
        ),
      );
      final binary = _BinaryPort(reply);
      final command = Command(
        version: protocolVersion,
        operation: Operation.DEVICE_NAME,
      );
      expect((await binary.request(command)).deviceName, reply.deviceName);
      for (final action in [Operation.SYNC, Operation.INSPECT_HOST]) {
        await expectLater(
          binary.request(Command(version: protocolVersion, operation: action)),
          throwsFormatException,
        );
      }
      reply.snapshot = Snapshot();
      await expectLater(binary.request(command), throwsFormatException);
      reply.clearDeviceName();
      await expectLater(binary.request(command), throwsFormatException);
      reply.clearSnapshot();
      reply.error = 'unavailable';
      expect((await binary.request(command)).error, 'unavailable');
    },
  );

  final peer = AccountDevice(id: 'peer', hostId: 'a' * 64);
  late _Port port;
  late DeviceNaming client;
  setUp(() {
    port = _Port();
    client = DeviceNaming(port, 'owner');
  });

  test(
    'new IPC IDs and pinned owner, peer and revision on every exchange',
    () async {
      final query = await client.perform(
        peer,
        DeviceNameAction.REQUEST_DEVICE_NAME,
      );
      final read = await client.perform(
        peer,
        DeviceNameAction.CHECK_DEVICE_NAME,
        requestId: query.requestId,
      );
      final set = await client.perform(
        peer,
        DeviceNameAction.SET_DEVICE_NAME,
        name: '客厅',
        revision: read.revision,
      );
      expect(port.commands.map((c) => c.commandId).toSet(), hasLength(3));
      for (final cmd in port.commands) {
        expect(cmd.operation, Operation.DEVICE_NAME);
        expect(cmd.commandId, matches(RegExp(r'^[0-9a-f]{32}$')));
        expect(cmd.deviceName.owner, 'owner');
        expect(cmd.deviceName.deviceId, peer.id);
        expect(cmd.deviceName.hostId, peer.hostId);
      }
      expect(port.commands[1].deviceName.requestId, query.requestId);
      expect(port.commands.last.deviceName.revision, 9);
      expect(port.commands.last.deviceName.name, '客厅');
      expect(set.requestId, port.commands.last.commandId);
    },
  );

  test('unversioned write and missing receipt fail before transport', () async {
    await expectLater(
      client.perform(peer, DeviceNameAction.SET_DEVICE_NAME, name: '书房'),
      throwsA(isA<DeviceNameFailure>()),
    );
    await expectLater(
      client.perform(peer, DeviceNameAction.CHECK_DEVICE_NAME),
      throwsA(isA<DeviceNameFailure>()),
    );
    expect(port.commands, isEmpty);
  });

  test(
    'stale, mismatched or malformed receipts never identify the peer',
    () async {
      for (final mutate in <void Function(Reply)>[
        (r) => r.version++,
        (r) => r.deviceName.deviceId = 'other',
        (r) => r.deviceName.requestId = 'stale',
        (r) => r.deviceName.state = DeviceNameState.NAME_READY,
        (r) => r.error = 'sensitive details',
        (r) => r.clearDeviceName(),
      ]) {
        port.alter = mutate;
        await expectLater(
          client.perform(peer, DeviceNameAction.REQUEST_DEVICE_NAME),
          throwsA(isA<DeviceNameFailure>()),
        );
      }
    },
  );
}
