// xcrun swiftc acp_test_peer.swift -o "$TMPDIR/acp-peer"
// OA_TEST_HOST=... ONAGENTS_TEST_ACP_FIXTURE="$TMPDIR/acp-peer" flutter test harness_ui_test.dart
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
    'device manager, authenticated receipts and isolated adapter sessions',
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
        final a = client('A'), b = client('B'), c = client('C');
        await ui.renameFixtureDevice(a, '随身电脑');
        await ui.renameFixtureDevice(b, '书房主机');
        await save(a, '编辑');
        await save(b, '审阅');
        await Future.wait([findAgent(a, '审阅'), findAgent(b, '编辑')]);
        final deviceB = (await roster(a)).devices.single;
        final deviceA = (await roster(b)).devices.single;
        final local = HarnessManager(b.transport, b.owner);
        final remote = HarnessManager(a.transport, a.owner, peer: deviceB);
        final access = HarnessManager(b.transport, b.owner, peer: deviceA);
        const list = HarnessAction.HARNESS_LIST;
        const ready = HarnessState.HARNESS_READY;
        expect((await remote.perform(list)).state, HarnessState.HARNESS_DENIED);
        expect((await roster(c)).devices, isEmpty);
        final grant = await access.perform(HarnessAction.HARNESS_GRANT);
        expect(grant.seconds, inInclusiveRange(290, 300));
        var view = await remote.perform(list);
        expect(view.state, ready);
        expect(view.agents.single.editable, isFalse);
        expect(view.installable, isEmpty);
        expect(view.agents.single.id, isNot('writer'));
        expect(
          (await remote.perform(
            HarnessAction.HARNESS_RENAME_AGENT,
            previous: view,
            agentId: view.agents.single.id,
            name: '越权',
          )).state,
          HarnessState.HARNESS_DENIED,
        );
        stdout.writeln(
          'PASS  independent grants, hidden slots, read-only member and account isolation',
        );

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

        await show(b, const Size(1230, 800));
        await ui.tap(t, key('local-harnesses'));
        await ui.tap(t, key('mount-harness'));
        await ui.tap(t, find.text('挂接 Kimi Code'));
        await ui.tap(t, find.text('检测并挂接'));
        await ui.visible(t, key('harness-kimi'));
        expect(find.textContaining('ACP v1'), findsWidgets);
        expect(t.takeException(), isNull);
        view = await remote.perform(list);
        expect(view.entries.map((e) => e.id), ['onagents', 'kimi']);
        expect(view.entries.last.service.version, '1.2.3');
        stdout.writeln(
          'PASS  desktop mount and read back an actual stdio test peer',
        );
        await show(a, const Size(390, 805));
        await ui.tap(t, key('manage-host-${deviceB.hostId}'));
        await ui.visible(t, key('harness-kimi'));
        await ui.tap(t, key('create-agent-onagents'));
        final nameField = find.descendant(
          of: key('managed-agent-name'),
          matching: find.byType(TextField),
        );
        await t.enterText(nameField, '审阅');
        await ui.tap(t, key('save-managed-agent'));
        await ui.visible(t, find.textContaining('#').last);
        view = await remote.perform(list);
        final member = view.agents.singleWhere((a) => a.editable);
        expect(view.agents.map((a) => a.name), ['审阅', '审阅']);
        final menu = key('agent-menu-${member.id}');
        await ui.tap(t, menu);
        await ui.tap(t, find.text('重命名'));
        await t.enterText(nameField, '校对');
        await ui.tap(t, key('save-managed-agent'));
        await ui.visible(t, find.text('校对'));
        final added = (await b.read(
          '',
        )).agents.singleWhere((a) => a.member.name == '校对');
        final thread = 'agent/${added.id}';
        Future<String> answer(String prompt) async {
          await b.send(thread, prompt, id: b.newId());
          final result = await until<ConversationView>('turn', () async {
            final v = await b.read(thread);
            return v.pending == 0 && v.messages.length.isEven ? v : null;
          });
          expect(
            result.messages.last.state,
            ChatState.POSTED,
            reason: result.messages.last.text,
          );
          return result.messages.last.text;
        }

        await answer('private-marker');
        await ui.tap(t, menu);
        await ui.tap(t, find.text('移至 Kimi Code'));
        await ui.tap(t, find.text('确认改绑'));
        await ui.visible(t, key('service-menu-kimi'));
        await ui.visible(t, find.text('校对'));
        expect(
          (await b.read(
            thread,
          )).agents.singleWhere((a) => a.id == added.id).harnessId,
          'kimi',
        );
        expect(await answer('首轮'), 'ACP #1');
        expect(await answer('再来一次'), 'ACP #2');
        expect(await control({'action': 'inferences', 'host': 'B'}), 1);
        await ui.tap(t, key('refresh-harnesses'));
        await ui.visible(t, find.textContaining('已连接 · 1 个智能体'));
        expect(t.takeException(), isNull);
        stdout.writeln(
          'PASS  390px remote creation, same-name targeting, rename and binding; no private replay, session reused',
        );
        await ui.tap(t, key('service-menu-kimi'));
        await ui.tap(t, find.text('停用'));
        await ui.tap(t, find.text('停用').last);
        await ui.visible(t, find.textContaining('已停用 · 1 个智能体'));
        expect(
          (await b.read(thread)).availableHarnesses,
          isNot(contains('kimi')),
        );
        expect((await b.read(thread)).messages, hasLength(6));
        view = await remote.perform(list);
        expect(
          (await remote.perform(
            HarnessAction.HARNESS_REMOVE,
            previous: view,
            harnessId: 'kimi',
          )).state,
          HarnessState.HARNESS_BUSY,
        );
        await access.perform(HarnessAction.HARNESS_REVOKE);
        expect(
          (await remote.perform(
            HarnessAction.HARNESS_ENABLE,
            previous: view,
            harnessId: 'kimi',
          )).state,
          HarnessState.HARNESS_DENIED,
        );
        await ui.tap(t, key('refresh-harnesses'));
        await ui.visible(t, find.textContaining('无管理权限'));
        expect(key('harness-kimi'), findsNothing);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
        await control({'action': 'restart', 'host': 'B'});
        var here = await local.perform(list);
        expect(here.entries.last.enabled, isFalse);
        expect(here.entries.last.connected, isFalse);
        expect(here.agents.last.harnessId, 'kimi');
        here = await local.perform(
          HarnessAction.HARNESS_ENABLE,
          previous: here,
          harnessId: 'kimi',
        );
        expect(await answer('重启后'), 'ACP #1');
        here = await local.perform(
          HarnessAction.HARNESS_ASSIGN,
          previous: here,
          agentId: added.id,
          harnessId: 'onagents',
        );
        here = await local.perform(
          HarnessAction.HARNESS_REMOVE,
          previous: here,
          harnessId: 'kimi',
        );
        expect(here.entries.single.id, 'onagents');
        expect((await b.read(thread)).messages, hasLength(8));
        expect(
          (await control({'action': 'account_audit'}) as Map)['violations'],
          isEmpty,
        );
        stdout.writeln(
          'PASS  pause, removal guard, revocation, restart, rebind, unmount and history retention',
        );
        if (ui.env.containsKey('ONAGENTS_TEST_KIMI')) {
          await show(a, const Size(1180, 760));
          await ui.tap(t, key('local-harnesses'));
          await ui.tap(t, key('mount-harness'));
          await ui.tap(t, find.text('挂接 Kimi Code'));
          await ui.tap(t, find.text('检测并挂接'));
          await ui.visible(t, key('harness-kimi'));
          final actual = await HarnessManager(
            a.transport,
            a.owner,
          ).perform(list);
          expect(actual.entries.last.service.name, 'kimi');
          expect(actual.entries.last.service.version, isNot('1.2.3'));
          await ui.capture('device-mount-mac');
          stdout.writeln(
            'PASS  installed Kimi Code isolated initialize, no live inference',
          );
        }
        expect(t.takeException(), isNull);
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
    skip:
        !Platform.isMacOS ||
        !ui.env.containsKey('OA_TEST_HOST') ||
        !ui.env.containsKey('ONAGENTS_TEST_ACP_FIXTURE'),
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
