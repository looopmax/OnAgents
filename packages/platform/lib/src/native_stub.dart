import 'package:onagents_client_sdk/onagents_client_sdk.dart';

bool get localAvailable => false;
LocalTransport localTransport() => throw UnsupportedError('本机服务仅在桌面完整包中可用。');

Future<void> ensureLocalHostStarted() async {}
