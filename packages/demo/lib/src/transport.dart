import 'dart:async';

import 'engine.dart';
import 'generated/demo.pb.dart';
import 'sample.dart';
import 'socket_stub.dart' if (dart.library.io) 'socket_io.dart' as native;

abstract interface class DemoLink {
  Stream<ServerFrame> get frames;
  Future<void> connect();
  void send(ClientCommand command);
  Future<void> close();
}

/// No network permission or certificate is required for the standalone demo.
class LocalLink implements DemoLink {
  final DemoEngine engine;
  LocalLink(this.engine);

  final _frames = StreamController<ServerFrame>();
  StreamSubscription<ServerFrame>? _listener;
  @override
  Stream<ServerFrame> get frames => _frames.stream;

  @override
  Future<void> connect() async {
    _listener = engine.frames.listen(_frames.add);
    send(ClientCommand(protocolVersion: wireVersion, action: Action.SYNC));
  }

  @override
  void send(ClientCommand command) {
    _frames.add(engine.dispatch(command));
  }

  @override
  Future<void> close() async {
    await _listener?.cancel();
    unawaited(_frames.close());
  }
}

DemoLink secureLink(String url, {String certificate = ''}) =>
    native.openLink(url, certificate);

void checkVersion(int version) {
  if (version != wireVersion) throw const FormatException('协议版本不兼容');
}
