import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_platform/onagents_platform.dart'
    show scopedDirectoryBookmark;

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

  test('private directory and non-macOS have no bookmark', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final bytes = await scopedDirectoryBookmark('');
    expect(bytes, isEmpty);
  });
}
