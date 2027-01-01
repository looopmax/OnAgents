import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'desktop_scenario.dart';
import 'desktop_ui_fixture.dart' as ui;

void main() {
  desktopScenario(
    'private facts have a source, require selection, and stay out of later prompts',
    'serve_private_facts.py',
    (t, client, _, _) async {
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
      await ui.tap(t, find.byTooltip('更多会话操作'));
      await ui.tap(t, open);
      await ui.tap(t, find.text('核对并保存'));
      await t.enterText(body, '三条以内，先说结论。');
      await t.pumpAndSettle();
      await ui.capture('private-fact-review');
      await ui.tap(t, find.text('确认保存'));
      await ui.visible(t, find.text('已保存 · 1 / 24'));
      await ui.tap(t, find.text('不带入记忆'));
      await send('给我一个开场白的思路。', 2);
      await ui.tap(t, find.byTooltip('更多会话操作'));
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
      await ui.tap(t, find.byTooltip('更多会话操作'));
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
    },
  );
}
