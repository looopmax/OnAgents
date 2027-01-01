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
import 'desktop_ui_fixture.dart' as ui;

void main() {
  final binding = LiveTestWidgetsFlutterBinding();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;
  testWidgets(
    'remote model read, switch and stop over real authenticated Hosts',
    (t) async {
      final real = ui.env['ONAGENTS_TEST_GGUF']?.isNotEmpty ?? false;
      final process = await Process.start(
        'python3',
        [
          '-B',
          'account_cluster.py',
          File(ui.env['OA_TEST_HOST']!).absolute.path,
        ],
        environment: {'ONAGENTS_TEST_MODEL_SWITCH': '1'},
      );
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
        expect(snapshot.usageReady, isTrue);
        expect(snapshot.recentCalls, 0);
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
        if (real) {
          expect(snapshot.engine, isTrue);
          expect(snapshot.stage, InstallStage.MISSING);
          expect(snapshot.canInstall, isTrue);
          await grants.perform(
            allow,
            scope: ModelAction.MODEL_INSTALL,
            confirmed: true,
            previous: await grants.perform(ModelAction.MODEL_ACCESS),
          );
          final installation = await remote.perform(read);
          expect(
            (await remote.perform(
              ModelAction.MODEL_INSTALL,
              previous: installation,
              confirmed: true,
            )).state,
            ModelState.MODEL_APPLIED,
          );
          final installed = await until<ModelReport>(
            'Host validation and activation',
            () async {
              final status = await remote.perform(read);
              return status.installing ? null : status;
            },
            seconds: 150,
          );
          expect(installed.stage, InstallStage.READY);
          expect(installed.received, installed.size);
          expect(installed.scope, ModelAction.MODEL_READ);
          stdout.writeln(
            'PASS staged GGUF installed through remote command, verified, test generation complete, Host ready',
          );
          expect(snapshot.received, snapshot.size);
          await grants.perform(
            allow,
            scope: ModelAction.MODEL_USE_LOCAL,
            confirmed: true,
            previous: await grants.perform(ModelAction.MODEL_ACCESS),
          );
          final permission = await remote.perform(read);
          final result = await remote.perform(
            ModelAction.MODEL_USE_LOCAL,
            previous: permission,
            confirmed: true,
          );
          expect(result.state, ModelState.MODEL_APPLIED);
          expect((await remote.perform(read)).apiDefault, isFalse);
          final agent = await findAgent(a, '审阅');
          final thread = 'remote/${agent.id}';
          await a.send(thread, '请用一句话说明月亮为什么会发光。', id: a.newId());
          final message = await until<ChatMessage>(
            'GGUF inference after switching the Host',
            () async {
              final history = await a.read(thread);
              return history.pending == 0 && history.messages.length == 2
                  ? history.messages.last
                  : null;
            },
            seconds: 150,
          );
          expect(message.state, ChatState.POSTED);
          expect(message.author, thread);
          expect(message.text.trim(), isNotEmpty);
          expect(await control({'action': 'inferences'}), 0);
          final usage = await remote.perform(read);
          expect(usage.usageReady, isTrue);
          expect(usage.recentCalls, 1);
          expect(usage.missingUsage, 0);
          expect(usage.inputTokens.toInt(), greaterThan(0));
          expect(usage.outputTokens.toInt(), greaterThan(0));
          stdout.writeln(
            'PASS account-only GGUF usage ${usage.inputTokens} input, ${usage.outputTokens} output',
          );
          stdout.writeln(
            'PASS B verified ${snapshot.received} bytes, A selected local GGUF and received ${message.text.trim().runes.length} characters from B, zero API calls',
          );
        } else {
          await control({'action': 'fixture-local-default'});
        }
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
        final afterStop = await remote.perform(read);
        expect(afterStop.running, isFalse);
        expect(afterStop.missingUsage, greaterThanOrEqualTo(1));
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
