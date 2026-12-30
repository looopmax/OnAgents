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
import 'hosts_ui_test.dart' as ui;
import 'smoke_support.dart' as smoke;

class _Local extends ui.SignedInFixture {
  _Local(this.id);
  final String id;
  @override
  GitHubAccount get account => GitHubAccount(id, '林彦', 'test-account');
}

void main() {
  final binding = LiveTestWidgetsFlutterBinding();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;
  testWidgets(
    'private facts have a source, require selection, and stay out of later prompts',
    (t) async {
      final child = await Process.start('python3', [
        '-B',
        'serve_private_facts.py',
        File(ui.env['OA_TEST_HOST']!).absolute.path,
      ]);
      final errors = child.stderr.listen(stderr.add);
      final out = StreamIterator(
        child.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );
      try {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        await ui.fonts();
        await binding.setSurfaceSize(const Size(1280, 860));
        expect(
          await out.moveNext().timeout(const Duration(seconds: 20)),
          isTrue,
        );
        final data = jsonDecode(out.current) as Map;
        final socket = data['socket'] as String;
        final user = data['user'] as String;
        await smoke.waitFor(socket, (r) => r.snapshot.apiReady, 'ready');
        final transport = NativeTransport('', socket);
        final client = ConversationClient(transport, user);
        await save(client, '小棠');
        await t.pumpWidget(
          RepaintBoundary(
            key: ui.frame,
            child: OnAgents(transport: transport, auth: _Local(user)),
          ),
        );
        final input = find.byKey(const ValueKey('message-input'));
        final open = find.byKey(const ValueKey('private-facts'));
        final body = find.byKey(const ValueKey('fact-body'));
        Future<void> send(String text, int step) async {
          await ui.visible(t, input);
          await t.enterText(input, text);
          await t.pumpAndSettle();
          await ui.tap(t, find.byTooltip('发送消息'));
          await ui.visible(
            t,
            find.textContaining('第 $step 次回复', findRichText: true),
          );
        }

        await send('我喜欢简洁的要点。', 1);
        await ui.tap(t, open);
        await ui.tap(t, find.text('核对并保存'));
        await t.enterText(body, '三条以内，先说结论。');
        await t.pumpAndSettle();
        await ui.capture('private-fact-review');
        await ui.tap(t, find.text('确认保存'));
        await ui.visible(t, find.text('已保存 · 1 / 24'));
        await ui.tap(t, find.text('不带入记忆'));
        await send('给我一个开场白的思路。', 2);
        await ui.tap(t, open);
        final dataBefore = (await client.read('agent/writer')).facts;
        expect(dataBefore.entries.single.text, '三条以内，先说结论。');
        final fact = dataBefore.entries.single;
        await ui.tap(t, find.byKey(ValueKey('pick-fact-${fact.id}')));
        await ui.capture('private-fact-choice');
        await ui.tap(t, find.text('本次使用 1 条'));
        await ui.visible(t, find.byTooltip('清空本次记忆'));
        await ui.capture('private-fact-attachment');
        await send('写一份周末读书会的邀请。', 3);
        expect(find.byTooltip('清空本次记忆'), findsNothing);
        await send('再安排一个提问环节。', 4);
        await ui.tap(t, open);
        await ui.tap(t, find.text('原消息'));
        await ui.visible(t, find.text('查看原消息'));
        expect(
          find.textContaining('我喜欢简洁的要点。', findRichText: true),
          findsWidgets,
        );
        await ui.tap(t, find.byTooltip('关闭').last);
        await ui.tap(t, find.text('修正'));
        await t.enterText(body, '不超过两句。');
        await ui.tap(t, find.text('确认修正'));
        await ui.visible(t, find.text('不超过两句。'));
        await ui.tap(t, find.byTooltip('移除记忆'));
        await ui.tap(t, find.text('移除记忆'));
        await ui.visible(t, find.text('已保存 · 0 / 24'));
        await ui.tap(t, find.text('不带入记忆'));
        await send('请写一份通知，周五发布读书会下期书单。', 5);
        await ui.tap(t, find.byKey(const ValueKey('open-chat-search')));
        final query = find.byKey(const ValueKey('chat-search-input'));
        await t.enterText(query, '哪天发版');
        await t.pumpAndSettle();
        await ui.tap(t, find.byTooltip('查找消息'));
        await ui.visible(t, find.text('匹配的消息 · 点按查看原文'));
        await ui.capture('chat-search');
        await ui.tap(t, find.text('请写一份通知，周五发布读书会下期书单。').last);
        await ui.visible(t, find.text('返回结果'));
        await ui.capture('chat-search-source');
        await ui.tap(t, find.text('打开对话'));
        final result = await client.read('agent/writer');
        expect(result.facts.entries, isEmpty);
        expect(result.facts.suggestions, isEmpty);
        expect(result.facts.excludedThrough, greaterThan(fact.source));
        expect(result.messages.first.text, '我喜欢简洁的要点。');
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
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
