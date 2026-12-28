import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'generated/local.pb.dart';
import 'transport.dart';

String get _host =>
    '${File(Platform.resolvedExecutable).parent.path}/onagents-host';

bool get localAvailable => Platform.isLinux && File(_host).existsSync();

LocalTransport localTransport() {
  final home = Platform.environment['HOME'];
  final socket = home != null && home.startsWith('/')
      ? '$home/.local/share/onagents/host.sock'
      : '';
  return NativeTransport(_host, socket);
}

class NativeTransport implements LocalTransport {
  NativeTransport(this.host, this.socketPath);
  final String host, socketPath;

  @override
  Future<void> start() async {
    // Only the package-adjacent Host is eligible, never PATH.
    await Process.start(host, const [], mode: ProcessStartMode.detached);
  }

  @override
  Future<Reply> request(Command command) async {
    // Report a bad environment through the connection UI, before spawning.
    if (socketPath.isEmpty) throw StateError('无法确定本机用户目录。');
    const timeout = Duration(seconds: 6);
    final bytes = command.writeToBuffer();
    if (bytes.length > 64 * 1024) throw const FormatException('命令过长。');
    final endpoint = InternetAddress(
      socketPath,
      type: InternetAddressType.unix,
    );
    final Socket socket;
    try {
      socket = await Socket.connect(endpoint, 0, timeout: timeout);
    } on SocketException catch (e) {
      // Linux ENOENT and ECONNREFUSED (including a stale socket after a crash).
      if (Platform.isLinux && const {2, 111}.contains(e.osError?.errorCode)) {
        throw const HarnessUnavailable();
      }
      rethrow;
    }
    try {
      socket.add(
        (ByteData(4)..setUint32(0, bytes.length)).buffer.asUint8List(),
      );
      socket.add(bytes);
      await socket.flush().timeout(timeout);
      final buffer = BytesBuilder(copy: false);
      await for (final chunk in socket.timeout(timeout)) {
        buffer.add(chunk);
        if (buffer.length > 1024 * 1024 + 4) {
          throw const FormatException('回执过长。');
        }
      }
      final data = buffer.takeBytes();
      if (data.length < 5 ||
          ByteData.sublistView(data).getUint32(0) != data.length - 4) {
        throw const FormatException('服务返回的消息不完整。');
      }
      final reply = Reply.fromBuffer(Uint8List.sublistView(data, 4));
      if (command.version == protocolVersion &&
          command.operation == Operation.SYNC &&
          const {1, 2}.contains(reply.version)) {
        throw LegacyHarness(reply.version);
      }
      if (reply.version != command.version) {
        throw const FormatException('请检查本机服务版本。');
      }
      return reply;
    } finally {
      socket.destroy();
    }
  }
}
