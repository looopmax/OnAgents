import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import '../account_link.dart';
import '../transport.dart';

/// Flutter-only entry point. The headless Dart SDK keeps its VM transport.
LocalTransport? applicationTransport() {
  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.windows ||
          // Flutter OH adds this enum value. Upstream Flutter lacks it.
          defaultTargetPlatform.name == 'ohos')) {
    return MobileTransport();
  }
  return localAvailable ? localTransport() : null;
}

/// The native host owns foreground, suspension and the workspace path.
/// Only typed bytes and an explicit restart cross the application channel.
class MobileTransport extends AccountTransport {
  @override
  final NearbyMac? nearby = defaultTargetPlatform == TargetPlatform.iOS
      ? _nearbyService()
      : null;

  static const channel = MethodChannel('dev.looopmax.onagents/harness.v1');

  Future<T?> _invoke<T>(String method, [Uint8List? body]) async {
    try {
      return await channel
          .invokeMethod<T>(method, body)
          .timeout(const Duration(seconds: 10));
    } on PlatformException catch (e) {
      if (e.code == 'binding_timeout') {
        throw TimeoutException('等待本机服务启动超时。');
      }
      if (e.code == 'storage') throw const WorkspaceUnavailable();
      if (e.code == 'stopped') throw const HarnessStopped();
      if (e.code == 'inactive') throw const HarnessInactive();
      if (e.code == 'invalid') throw const FormatException('无效的原生桥接参数。');
      rethrow;
    }
  }

  @override
  Future<void> start() => _invoke<void>('start');

  @override
  Future<Uint8List> exchange(Uint8List body) async {
    final result = await _invoke<Uint8List>('exchange', body);
    if (result == null) throw const FormatException('未收到本机回执。');
    return result;
  }
}

NearbyMac _nearbyService() {
  const bridge = MethodChannel('onagents/nearby.v1');
  final peer = NearbyMac((method, [arguments]) async {
    final sent = await bridge
        .invokeMethod<bool>(method, arguments)
        .timeout(const Duration(seconds: 6));
    return sent == true;
  });
  bridge.setMethodCallHandler((event) async {
    if (event.arguments is! Map) return false;
    return peer.event(event.method, event.arguments as Map<Object?, Object?>);
  });
  return peer;
}
