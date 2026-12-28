import 'generated/local.pb.dart';

export 'native_stub.dart' if (dart.library.io) 'native_io.dart';

/// No listener owns the endpoint. A timeout, rejected command, incompatible
/// reply or dropped connection must never trigger a second launch.
class HarnessUnavailable implements Exception {
  const HarnessUnavailable();
}

abstract interface class LocalTransport {
  Future<void> start();
  Future<Reply> request(Command command);
}
