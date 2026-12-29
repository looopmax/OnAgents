/// Transport-only entry point for the Dart VM and integration checks.
library;

export 'src/native_stub.dart'
    if (dart.library.io) 'native.dart'
    show localAvailable, localTransport, ensureLocalHostStarted;
