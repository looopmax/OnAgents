import 'package:protobuf/protobuf.dart' show InvalidProtocolBufferException;
import 'dart:async';
import 'dart:io';

import 'onagents_demo.dart';

/// Single shared, ephemeral test space. Never expose to untrusted networks.
class DemoServer {
  DemoServer._(this._http, this.engine) {
    _events = engine.frames.listen(_broadcast);
    _http.listen(_handle);
  }
  final HttpServer _http;
  final DemoEngine engine;
  final _sockets = <WebSocket>{};
  late final StreamSubscription<ServerFrame> _events;
  int get port => _http.port;

  static Future<DemoServer> start({
    required String cert,
    required String key,
    int port = 0,
    String address = '127.0.0.1',
    Duration interval = const Duration(milliseconds: 55),
  }) async {
    final context = SecurityContext()
      ..useCertificateChain(cert)
      ..usePrivateKey(key);
    final http = await HttpServer.bindSecure(address, port, context);
    return DemoServer._(http, DemoEngine(interval: interval));
  }

  Future<void> _handle(HttpRequest request) async {
    if (request.uri.path != '/demo' ||
        !WebSocketTransformer.isUpgradeRequest(request) ||
        request.headers['origin'] != null) {
      request.response.statusCode = HttpStatus.forbidden;
      await request.response.close();
      return;
    }
    final socket = await WebSocketTransformer.upgrade(request);
    _sockets.add(socket);
    socket.listen(
      (data) {
        if (data is! List<int> || data.length > 16384) {
          socket.close(WebSocketStatus.messageTooBig);
          return;
        }
        try {
          final command = ClientCommand.fromBuffer(data);
          final reply = engine.dispatch(command);
          socket.add(reply.writeToBuffer());
          if (command.action != Action.SYNC && reply.error.isEmpty) {
            _broadcast(engine.snapshot(), except: socket);
          }
        } on InvalidProtocolBufferException {
          socket.close(WebSocketStatus.invalidFramePayloadData);
        }
      },
      onError: (Object _) {
        _sockets.remove(socket);
      },
      onDone: () {
        _sockets.remove(socket);
      },
    );
  }

  void _broadcast(ServerFrame frame, {WebSocket? except}) {
    final bytes = frame.writeToBuffer();
    for (final s in _sockets) {
      if (s != except && s.readyState == WebSocket.open) s.add(bytes);
    }
  }

  Future<void> close() async {
    await _events.cancel();
    engine.dispose();
    for (final socket in _sockets.toList()) {
      await socket.close();
    }
    await _http.close(force: true);
  }
}
