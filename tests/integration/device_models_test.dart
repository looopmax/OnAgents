// OA_TEST_HOST=... flutter test device_models_test.dart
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

import 'account_smoke.dart' show findAgent, roster, save, until;
import 'hosts_ui_test.dart' as ui;

void main() {
  final binding = LiveTestWidgetsFlutterBinding();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;
  testWidgets(
    'remote model read, switch and stop over real authenticated Hosts',
    (t) async {
      final process = await Process.start('python3', [
        '-B',
        'account_cluster.py',
        File(ui.env['OA_TEST_HOST']!).absolute.path,
      ]);
      final errors = process.stderr.listen(stderr.add);
      final output = StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );
      Future<dynamic> control([Map<String, dynamic>? command]) async {
        if (command != null) {
          process.stdin.writeln(jsonEncode(command));
          await process.stdin.flush();
        }
        expect(
          await output.moveNext().timeout(const Duration(seconds: 30)),
          isTrue,
        );
        return jsonDecode(output.current);
      }

      try {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        await ui.fonts();
        final info = await control() as Map;
        final sockets = (info['sockets'] as Map).cast<String, String>();
        final owners = (info['owners'] as Map).cast<String, String>();
        ConversationClient client(String n) =>
            ConversationClient(NativeTransport('', sockets[n]!), owners[n]!);
        final a = client('A'), b = client('B');
        await ui.renameFixtureDevice(a, '随身电脑');
        await ui.renameFixtureDevice(b, '书房主机');
        await save(a, '编辑');
        await save(b, '审阅');
        await Future.wait([findAgent(a, '审阅'), findAgent(b, '编辑')]);
        final deviceB = (await roster(a)).devices.single;
        final deviceA = (await roster(b)).devices.single;
        Finder key(String id) => find.byKey(ValueKey(id));
        Future<void> show(ConversationClient client, Size size) async {
          await t.pumpWidget(const SizedBox.shrink());
          await t.pumpAndSettle();
          await binding.setSurfaceSize(size);
          await t.pumpWidget(
            RepaintBoundary(
              key: ui.frame,
              child: OnAgents(
                auth: ui.SignedInFixture(client.owner, '本地验证'),
                transport: client.transport,
              ),
            ),
          );
          if (size.width < 750) await ui.tap(t, find.byTooltip('打开导航'));
          await ui.tap(t, key('settings'));
          await ui.tap(t, find.text('设备与 Harness').first);
        }

        final remote = DeviceModels(a.transport, a.owner, deviceB);
        final grants = DeviceModels(b.transport, b.owner, deviceA);
        const read = ModelAction.MODEL_READ;
        const allow = ModelAction.MODEL_ALLOW;
        const use = ModelAction.MODEL_USE_API;
        const denied = ModelState.MODEL_DENIED;
        const ok = ModelState.MODEL_ALLOWED;
        expect((await remote.perform(read)).state, denied);
        final harness = HarnessManager(b.transport, b.owner, peer: deviceA);
        await harness.perform(HarnessAction.HARNESS_GRANT);
        expect((await remote.perform(read)).state, denied);
        await show(b, const Size(1190, 820));
        await ui.tap(t, key('manage-host-${deviceA.hostId}'));
        await ui.tap(t, key('device-models'));
        await ui.visible(t, key('model-share'));
        await ui.visible(t, find.textContaining('查看或操作本机模型'));
        await grants.perform(allow, scope: read, confirmed: true);
        await ui.tap(t, find.byTooltip('刷新模型'));
        await ui.visible(t, find.text('撤销模型授权'));
        expect(t.takeException(), isNull);
        await ui.capture('model-control-desktop');
        stdout.writeln('PASS desktop model access panel');
        final snapshot = await remote.perform(read);
        expect(snapshot.state, ok);
        expect(snapshot.size, greaterThan(1000000000));
        expect(snapshot.apiReady, isTrue);
        expect(snapshot.apiDefault, isTrue);
        expect(snapshot.toString(), isNot(contains('http')));
        await show(a, const Size(375, 760));
        await ui.tap(t, key('manage-host-${deviceB.hostId}'));
        await ui.tap(t, key('device-models'));
        await ui.visible(t, find.textContaining('可用内存'));
        expect(find.textContaining('Qwen3'), findsOneWidget);
        expect(key('model-change'), findsNothing);
        expect(t.takeException(), isNull);
        await ui.capture('model-control-mobile');
        stdout.writeln('PASS phone model resource panel');
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
        await control({'action': 'fixture-local-default'});
        await grants.perform(
          allow,
          scope: use,
          confirmed: true,
          previous: await grants.perform(ModelAction.MODEL_ACCESS),
        );
        final permission = await remote.perform(read);
        expect(permission.apiDefault, isFalse);
        expect(permission.scope, use);
        final switched = await remote.perform(
          use,
          previous: permission,
          confirmed: true,
        );
        expect(switched.state, ModelState.MODEL_APPLIED);
        expect(
          (await remote.perform(
            use,
            previous: permission,
            confirmed: true,
          )).state,
          denied,
        );
        expect((await remote.perform(read)).apiDefault, isTrue);
        await control({'action': 'hold'});
        await b.send(
          'agent/writer',
          'synthetic controlled stop',
          id: b.newId(),
        );
        await until(
          'started',
          () async => (await remote.perform(read)).canStop ? true : null,
        );
        await grants.perform(
          allow,
          scope: ModelAction.MODEL_STOP,
          confirmed: true,
          previous: await grants.perform(ModelAction.MODEL_ACCESS),
        );
        final busy = await remote.perform(read);
        expect(busy.running, isTrue);
        expect(
          (await remote.perform(
            ModelAction.MODEL_STOP,
            previous: busy,
            confirmed: true,
          )).state,
          ModelState.MODEL_APPLIED,
        );
        await control({'action': 'release'});
        expect((await remote.perform(read)).running, isFalse);
        await grants.perform(ModelAction.MODEL_REVOKE);
        expect((await remote.perform(read)).state, denied);
        stdout.writeln(
          'PASS  separate model grants, 375pt account manager, isolated API switch, replay denial, stop generation and revoke',
        );
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
        await process.stdin.close();
        await output.cancel();
        final code = await process.exitCode.timeout(
          const Duration(seconds: 20),
        );
        await errors.cancel();
        debugDefaultTargetPlatformOverride = null;
        expect(code, 0);
      }
    },
    skip: !Platform.isMacOS || !ui.env.containsKey('OA_TEST_HOST'),
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
