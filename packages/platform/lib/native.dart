import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'src/desktop_socket.dart';

export 'src/remote_sessions.dart';

String get _host =>
    '${File(Platform.resolvedExecutable).parent.path}/onagents-host';

bool get localAvailable =>
    (Platform.isLinux || Platform.isMacOS) && File(_host).existsSync();

LocalTransport localTransport() {
  return NativeTransport(_host, DesktopSocket.host.path);
}

class NativeTransport extends BinaryTransport {
  NativeTransport(this.host, this.socketPath);
  final String host, socketPath;

  // A custom Host socket (including an integration fixture) must never
  // query another workspace via the system default sync endpoint.
  bool get usesLocalSocket =>
      socketPath.isNotEmpty && socketPath == DesktopSocket.host.path;

  @override
  Future<void> start() async {
    // Only the package-adjacent Host is eligible, never PATH.
    await Process.start(host, const [], mode: ProcessStartMode.detached);
  }

  @override
  Future<Uint8List> exchange(Uint8List bytes) async {
    // Report a bad environment through the connection UI, before spawning.
    if (socketPath.isEmpty) throw StateError('本机用户目录无效或路径过长。');
    const timeout = Duration(seconds: 6);
    final endpoint = InternetAddress(
      socketPath,
      type: InternetAddressType.unix,
    );
    final Socket socket;
    try {
      socket = await Socket.connect(endpoint, 0, timeout: timeout);
    } on SocketException catch (e) {
      // Unix ENOENT and ECONNREFUSED (including a stale socket after a crash).
      if ((Platform.isLinux || Platform.isMacOS) &&
          const {2, 61, 111}.contains(e.osError?.errorCode)) {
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
        if (buffer.length > maxReplyBytes + 4) {
          throw const FormatException('回执过长。');
        }
      }
      final data = buffer.takeBytes();
      if (data.length < 5 ||
          ByteData.sublistView(data).getUint32(0) != data.length - 4) {
        throw const FormatException('服务返回的消息不完整。');
      }
      return Uint8List.sublistView(data, 4);
    } finally {
      socket.destroy();
    }
  }
}

Future<void> ensureLocalHostStarted() async {
  if (!localAvailable) return;
  final socketPath = DesktopSocket.host.path;
  if (socketPath.isEmpty) return;
  try {
    final s = await Socket.connect(
      InternetAddress(socketPath, type: InternetAddressType.unix),
      0,
      timeout: const Duration(milliseconds: 800),
    );
    s.destroy();
    return;
  } catch (_) {}
  await Process.start(_host, const [], mode: ProcessStartMode.detached);
}
