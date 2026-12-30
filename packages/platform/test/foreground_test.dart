import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('dev.looopmax.onagents/harness.v1');
  final command = Command(version: protocolVersion, operation: Operation.SYNC);

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('iOS routes through the same channel with client-side account sync', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(applicationTransport(), isA<MobileTransport>());
  });

  for (final platform in TargetPlatform.values.where((p) => p.name == 'ohos')) {
    test('Flutter OH uses the native N-API account controller', () {
      debugDefaultTargetPlatformOverride = platform;
      expect(applicationTransport(), isA<MobileTransport>());
    });
  }

  test('Windows uses the controller in a separate local process', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    expect(applicationTransport(), isA<MobileTransport>());
  });

  test(
    'Android sends only the original v3 body and an explicit restart',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final link = applicationTransport();
      expect(link, isA<MobileTransport>());
      final methods = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        if (call.method == 'start') {
          expect(call.arguments, isNull);
          return null;
        }
        expect(call.arguments, isA<Uint8List>());
        expect(call.arguments, command.writeToBuffer());
        return Reply(
          version: protocolVersion,
          snapshot: Snapshot(device: DeviceProfile(platform: 'Android')),
        ).writeToBuffer();
      });
      expect(
        (await link!.request(command)).snapshot.device.platform,
        'Android',
      );
      await link.start();
      expect(methods, ['exchange', 'start']);
    },
  );

  test('platform errors never turn into a missing Linux listener', () async {
    final link = MobileTransport();
    for (final entry in {
      'binding_timeout': isA<TimeoutException>(),
      'inactive': isA<HarnessInactive>(),
      'stopped': isA<HarnessStopped>(),
      'invalid': isA<FormatException>(),
      'storage': isA<WorkspaceUnavailable>(),
      'internal': isA<PlatformException>(),
    }.entries) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: entry.key);
      });
      await expectLater(link.request(command), throwsA(entry.value));
    }
  });

  test(
    'missing or malformed native replies cannot acknowledge a write',
    () async {
      final link = MobileTransport();
      final save = Command(
        version: protocolVersion,
        operation: Operation.SAVE_MEMBER,
      );
      for (final response in [
        null,
        Uint8List(0),
        Uint8List(maxReplyBytes + 1),
        Reply(version: protocolVersion, stopping: true).writeToBuffer(),
      ]) {
        messenger.setMockMethodCallHandler(channel, (call) async => response);
        await expectLater(link.request(save), throwsFormatException);
      }
    },
  );
}
