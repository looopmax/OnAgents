// Flutter, a real desktop Harness, a disposable account server and a
// loopback model. The Python peer checks each inference request independently.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/main.dart' show OnAgents;
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';
import 'package:onagents_platform/onagents_platform.dart';

import 'account_smoke.dart' show save;
import 'desktop_ui_fixture.dart' as ui;
import 'smoke_support.dart' as smoke;

class _Local extends ui.SignedInFixture {
  _Local(this.id);
  final String id;
  @override
  GitHubAccount get account => GitHubAccount(id, '林彦', 'test-account');
}

typedef WorkspaceScenario =
    Future<void> Function(
      WidgetTester,
      ConversationClient,
      Future<void> Function(),
      bool,
    );

void desktopScenario(String title, String program, WorkspaceScenario run) {
  final binding = LiveTestWidgetsFlutterBinding();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;
  testWidgets(title, (t) async {
    final child = await Process.start('python3', [
      '-B',
      program,
      File(ui.env['OA_TEST_HOST']!).absolute.path,
    ]);
    final errors = child.stderr.listen(stderr.add);
    final out = StreamIterator(
      child.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    try {
      debugDefaultTargetPlatformOverride = Platform.isMacOS
          ? TargetPlatform.macOS
          : TargetPlatform.linux;
      await ui.fonts();
      await binding.setSurfaceSize(const Size(1280, 860));
      expect(await out.moveNext().timeout(const Duration(seconds: 60)), isTrue);
      final data = jsonDecode(out.current) as Map;
      final socket = data['socket'] as String;
      final user = data['user'] as String;
      final local = data['local'] == true;
      await smoke.waitFor(
        socket,
        (r) =>
            r.snapshot.apiReady &&
            (!local || r.snapshot.localModel.stage == InstallStage.READY),
        'ready',
      );
      final transport = NativeTransport('', socket);
      final client = ConversationClient(transport, user);
      await save(client, '小棠');
      await t.pumpWidget(
        RepaintBoundary(
          key: ui.frame,
          child: OnAgents(transport: transport, auth: _Local(user)),
        ),
      );
      Future<void> rotate() async {
        child.stdin.writeln('rotate');
        expect(
          await out.moveNext().timeout(const Duration(seconds: 15)),
          isTrue,
        );
        expect(out.current, 'updated');
      }

      await run(t, client, rotate, local);
      expect(t.takeException(), isNull);
      child.stdin.writeln('done');
    } finally {
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
      debugDefaultTargetPlatformOverride = null;
      await binding.setSurfaceSize(null);
      await child.stdin.close();
      await out.cancel();
      final code = await child.exitCode.timeout(
        const Duration(seconds: 20),
        onTimeout: () {
          child.kill();
          return -1;
        },
      );
      await errors.cancel();
      expect(code, 0);
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}
