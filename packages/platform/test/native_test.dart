import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';
import 'package:onagents_platform/src/desktop_socket.dart';

void main() {
  test('Unix socket names fit the sandbox without moving the workspace', () {
    const suffix = '/.local/share/onagents/host.sock';
    final home = "/${'a' * (102 - suffix.length)}";
    const host = DesktopSocket.host;
    const sync = DesktopSocket.sync;
    expect(host.resolve(home, mac: true), '$home$suffix');
    expect(
      sync.resolve('$home/', mac: true),
      '$home/.local/share/onagents/sync.sock',
    );
    final long = '$home家';
    expect(host.resolve(long, mac: true), '$long/.onagents/host');
    expect(sync.resolve(long, mac: true), '$long/.onagents/sync');
    expect(host.resolve(long, mac: false), '$long$suffix');
    for (final invalid in [null, 'relative', "/${'家' * 32}"]) {
      expect(host.resolve(invalid, mac: true), isEmpty);
      expect(sync.resolve(invalid, mac: true), isEmpty);
    }
  });

  group('Unix transport', () {
    late Directory directory;
    late String path;
    late NativeTransport transport;
    final command = Command(
      version: protocolVersion,
      operation: Operation.SYNC,
    );

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('oa-transport-');
      path = '${directory.path}/test.sock';
      transport = NativeTransport('', path);
    });

    tearDown(() async => directory.delete(recursive: true));

    Future<void> send(List<int> body, {int? length}) async {
      final server = await ServerSocket.bind(
        InternetAddress(path, type: InternetAddressType.unix),
        0,
      );
      addTearDown(server.close);
      server.listen((socket) {
        final received = BytesBuilder();
        socket.listen((chunk) async {
          received.add(chunk);
          if (received.length < 4 + command.writeToBuffer().length) return;
          final data = received.takeBytes();
          expect(ByteData.sublistView(data).getUint32(0), data.length - 4);
          expect(Command.fromBuffer(data.sublist(4)), command);
          final header = ByteData(4)..setUint32(0, length ?? body.length);
          socket.add(header.buffer.asUint8List());
          await socket.flush();
          socket.add(body);
          await socket.close();
        }, onDone: socket.destroy);
      });
    }

    test('big-endian framing can carry a split, valid protobuf body', () async {
      final reply = Reply(
        version: protocolVersion,
        snapshot: Snapshot(total: 38),
      );
      await send(reply.writeToBuffer());
      expect(await transport.request(command), reply);
    });

    test(
      'a short reply is a protocol error, not permission to launch',
      () async {
        await send([8, 3], length: 4);
        await expectLater(transport.request(command), throwsFormatException);
      },
    );

    test('only an absent listener gives the SDK a launch signal', () async {
      await expectLater(
        transport.request(command),
        throwsA(isA<HarnessUnavailable>()),
      );
      final badEnvironment = NativeTransport('', '');
      await expectLater(badEnvironment.request(command), throwsStateError);
    });
  }, skip: !Platform.isLinux && !Platform.isMacOS);
}
