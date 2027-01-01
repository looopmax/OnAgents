import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';

// These tests use isolated temporary Host roots, never a cloud account.
class SignedInFixture extends Fake implements GitHubAuth {
  SignedInFixture([String owner = 'integration', String displayName = '本地测试'])
    : account = GitHubAccount(owner, displayName, 'integration');

  @override
  final GitHubAccount account;
  @override
  Stream<AuthProblem> get invalidations => const Stream.empty();
  @override
  Future<bool> restore() async => true;
  @override
  void resume() {}
  @override
  void dispose() {}
}

final env = Platform.environment;
final frame = GlobalKey();

Future<void> renameFixtureDevice(ConversationClient client, String name) async {
  final reply = await client.transport.request(
    Command(version: protocolVersion, operation: Operation.SYNC),
  );
  final profile = reply.snapshot.device;
  final renamed = await client.transport.request(
    Command(
      version: protocolVersion,
      operation: Operation.RENAME_DEVICE,
      deviceId: profile.id,
      revision: profile.revision,
      text: name,
      commandId: client.newId(),
    ),
  );
  expect(renamed.error, isEmpty);
}

Future<void> fonts() async {
  // Optional evidence on machines with CJK fonts. The tests need no fonts.
  for (final (family, path) in [
    ('Roboto', env['OA_TEST_FONT']),
    if (Platform.isMacOS) ...[
      ('.AppleSystemUIFont', env['OA_TEST_FONT']),
      ('PingFang SC', env['OA_TEST_FONT']),
    ],
    ('Noto Sans CJK SC', env['OA_TEST_FONT']),
    ('monospace', env['OA_TEST_MONO']),
    ('MaterialIcons', env['OA_TEST_MATERIAL_ICONS']),
    ('packages/lucide_icons_flutter/Lucide', env['OA_TEST_ICONS']),
  ]) {
    if (path != null) {
      final loader = FontLoader(family)
        ..addFont(File(path).readAsBytes().then(ByteData.sublistView));
      await loader.load();
    }
  }
}

Future<void> capture(String name) async {
  final dir = env['OA_TEST_PICTURES'];
  if (dir == null) return;
  final boundary =
      frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: 1.25);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  await File('$dir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  image.dispose();
}

Future<void> visible(WidgetTester t, Finder finder) async {
  final watch = Stopwatch()..start();
  while (finder.evaluate().isEmpty) {
    if (watch.elapsed > const Duration(seconds: 14)) {
      fail('Timed out waiting for $finder');
    }
    await t.pump(const Duration(milliseconds: 100));
  }
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, Finder finder) async {
  await visible(t, finder);
  await t.ensureVisible(finder.first);
  await t.tap(finder.first);
  await t.pumpAndSettle();
}
