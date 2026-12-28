import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'generated/local.pb.dart';
import 'transport.dart';

String get _host =>
    '${File(Platform.resolvedExecutable).parent.path}/onagents-host';

bool get localAvailable => Platform.isLinux && File(_host).existsSync();

LocalTransport localTransport() {
  final env = Platform.environment;
  final xdg = env['XDG_DATA_HOME'];
  final root = xdg != null && xdg.startsWith('/')
      ? xdg
      : "${env['HOME']}/.local/share";
  return NativeTransport(_host, '$root/onagents/host.sock');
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
    const timeout = Duration(seconds: 6);
    final bytes = command.writeToBuffer();
    if (bytes.length > 64 * 1024) throw const FormatException('命令过长。');
    final endpoint = InternetAddress(
      socketPath,
      type: InternetAddressType.unix,
    );
    final socket = await Socket.connect(endpoint, 0, timeout: timeout);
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
      if (reply.version != 1) throw const FormatException('请更新本机服务。');
      return reply;
    } finally {
      socket.destroy();
    }
  }
}
