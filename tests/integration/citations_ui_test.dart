import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents/workspace/thread.dart';

import 'desktop_scenario.dart';
import 'desktop_ui_fixture.dart' as ui;

void main() {
  desktopScenario(
    'reviewing a local quotation keeps source context and draft private',
    'serve_citations.py',
    (t, client, _, _) async {
      const origin = 'group/checklist';
      const target = 'agent/writer';
      const quote = '遇到重名设备时，请先核对设备指纹。';
      const draft = '检查未发送的草稿';
      await ui.visible(t, find.byKey(const ValueKey('message-input')));
      await client.request(
        ConversationCommand(
          action: ConversationAction.SAVE_GROUP,
          thread: origin,
          group: ChatGroup(
            id: 'checklist',
            name: '本地联测备忘',
            agentIds: ['writer'],
            lead: 'writer',
          ),
        ),
      );
      await client.send(origin, '不要移交的记录', id: client.newId());
      await client.send(origin, quote, id: client.newId());
      // The group was created by a second client. Load the new membership
      // before opening search, which closes on any membership change.
      await t.widget<ThreadPane>(find.byType(ThreadPane)).state.select(target);
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('message-input')), draft);
      await t.pumpAndSettle();
      await ui.tap(t, find.byKey(const ValueKey('open-chat-search')));
      await t.enterText(
        find.byKey(const ValueKey('chat-search-input')),
        '重名设备',
      );
      await t.pumpAndSettle();
      await ui.tap(t, find.byTooltip('查找消息'));
      await ui.visible(t, find.text('匹配的消息 · 点按查看原文'));
      await ui.tap(t, find.text(quote).last);
      await ui.visible(t, find.text('返回结果'));
      final state = t.widget<ThreadPane>(find.byType(ThreadPane)).state;
      expect(state.selected, target);
      expect(state.privateFacts, isNotNull);
      expect(state.ready, isTrue);
      final review = find.byKey(const ValueKey('review-citation'));
      await ui.tap(t, review);
      await ui.visible(t, find.text('将发送以下摘录'));
      await ui.tap(t, find.text('返回原文'));
      expect((await client.read(target)).messages, isEmpty);
      await ui.tap(t, review);
      await ui.tap(t, find.byKey(const ValueKey('send-citation')));
      await ui.visible(t, find.textContaining('第 1 次回复', findRichText: true));
      final page = await client.read(target);
      expect(page.messages, hasLength(2));
      expect(page.messages.first.citationState, CitationState.CITED_SNAPSHOT);
      expect(page.draft, draft);
      expect((await client.read(origin)).messages, hasLength(2));
    },
  );
}
