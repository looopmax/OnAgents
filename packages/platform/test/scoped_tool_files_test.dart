import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_platform/onagents_platform.dart'
    show scopedDirectoryBookmark, scopedFileBookmark;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dev.looopmax.onagents/scoped-tools.v1');

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('macOS directory bookmark is an ephemeral byte result', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    MethodCall? seen;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          seen = call;
          return Uint8List.fromList([1, 2, 3, 4]);
        });
    final bytes = await scopedDirectoryBookmark('/Volumes/External/Work');
    expect(seen?.method, 'directoryBookmark');
    expect(seen?.arguments, '/Volumes/External/Work');
    expect(bytes, [1, 2, 3, 4]);
  });

  test(
    'file bookmark asks only for the exact file, never falls back',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            if (calls.length == 1) return Uint8List.fromList([7, 4]);
            if (calls.length == 2) return Uint8List(0);
            throw PlatformException(
              code: 'denied',
              message: 'secret bookmark path',
            );
          });
      const file = '/Volumes/External/Work/计划.txt';
      expect(await scopedFileBookmark(file), [7, 4]);
      for (var i = 0; i < 2; i++) {
        await expectLater(
          scopedFileBookmark(file),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              '授权已失效，请重新选择。',
            ),
          ),
        );
      }
      expect(calls.map((c) => c.method), List.filled(3, 'fileBookmark'));
      expect(calls.map((c) => c.arguments), List.filled(3, file));
    },
  );

  test('private directory and non-macOS have no bookmark', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final bytes = await scopedDirectoryBookmark('');
    expect(bytes, isEmpty);
    expect(await scopedFileBookmark('/tmp/example.txt'), isEmpty);
  });
}
