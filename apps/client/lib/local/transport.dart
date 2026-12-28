import 'generated/local.pb.dart';

export 'native_stub.dart' if (dart.library.io) 'native_io.dart';

abstract interface class LocalTransport {
  Future<void> start();
  Future<Reply> request(Command command);
}
