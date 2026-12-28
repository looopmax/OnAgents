import 'transport.dart';

bool get localAvailable => false;
LocalTransport localTransport() => throw UnsupportedError('本机服务仅在桌面完整包中可用。');
