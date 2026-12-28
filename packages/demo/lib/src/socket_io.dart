import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'generated/demo.pb.dart';
import 'sample.dart';
import 'transport.dart';

DemoLink openLink(String url, String certificate) =>
    _SocketLink(url, certificate);

// Keep one base64-encoded DER certificate in the build configuration.
// iOS accepts DER directly. Dart's other native backends expect PEM or PKCS#12.
SecurityContext _trust(String certificate) {
  if (certificate.isEmpty) return SecurityContext.defaultContext;
  final der = base64Decode(certificate);
  final context = SecurityContext();
  if (Platform.isIOS) {
    context.setTrustedCertificatesBytes(der);
  } else {
    final encoded = base64Encode(der);
    final lines = RegExp('.{1,64}').allMatches(encoded).map((m) => m[0]);
    final pem =
        '-----BEGIN CERTIFICATE-----\n${lines.join('\n')}\n'
        '-----END CERTIFICATE-----\n';
    context.setTrustedCertificatesBytes(ascii.encode(pem));
  }
  return context;
}

class _SocketLink implements DemoLink {
  _SocketLink(this.url, this.certificate);
  final String url, certificate;
  final _frames = StreamController<ServerFrame>();
  WebSocket? _socket;
  HttpClient? _client;
  bool _closed = false;

  @override
  Stream<ServerFrame> get frames => _frames.stream;

  @override
  Future<void> connect() async {
    if (Uri.parse(url).scheme != 'wss') {
      throw const FormatException('只允许 WSS 连接');
    }
    _client = HttpClient(context: _trust(certificate))
      ..connectionTimeout = const Duration(seconds: 5);
    final socket = await WebSocket.connect(
      url,
      customClient: _client,
    ).timeout(const Duration(seconds: 8));
    if (_closed) {
      await socket.close();
      return;
    }
    _socket = socket..pingInterval = const Duration(seconds: 5);
    socket
        .map((packet) {
          if (packet is! List<int> || packet.length > 4 * 1024 * 1024) {
            throw const FormatException('无效的消息帧');
          }
          final result = ServerFrame.fromBuffer(packet);
          checkVersion(result.protocolVersion);
          return result;
        })
        .listen(
          (f) {
            if (!_closed) _frames.add(f);
          },
          onError: (Object e) {
            if (!_closed) _frames.addError(e);
          },
          onDone: close,
        );
    send(ClientCommand(action: Action.SYNC, protocolVersion: wireVersion));
  }

  @override
  void send(ClientCommand command) {
    if (_closed || _socket == null) throw StateError('连接不可用');
    _socket!.add(command.writeToBuffer());
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _client?.close(force: true);
    unawaited(_socket?.close());
    unawaited(_frames.close());
  }
}
