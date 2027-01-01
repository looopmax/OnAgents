import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'account_smoke.dart' show until;
import 'desktop_scenario.dart';
import 'desktop_ui_fixture.dart' as ui;

void main() {
  desktopScenario(
    'the desktop editor changes only one agent on one configured model',
    'serve_generation.py',
    (t, client, rotate, local) async {
      final input = find.byKey(const ValueKey('message-input'));
      const first = 'agent/writer';
      const second = 'agent/reviewer';
      await ui.visible(t, input);
      await ui.tap(t, find.byTooltip('智能体设置'));
      final control = find.byKey(const ValueKey('custom-inference'));
      await ui.tap(t, control);
      Future<void> change(String name, double value) async {
        final field = find.byKey(ValueKey('inference-$name'));
        await ui.visible(t, field);
        t.widget<Slider>(field).onChanged!(value);
        await t.pumpAndSettle();
      }

      await change('temperature', 12);
      await change('output', 256);
      await change('input', 1024);
      await Scrollable.ensureVisible(t.element(control), alignment: 0.22);
      await t.pumpAndSettle();
      await ui.capture('agent-tuning');
      await ui.tap(t, find.text('保存'));
      await ui.visible(t, input);
      await t.enterText(input, '独立参数验证，给读书会取个名字。');
      await t.pumpAndSettle();
      await ui.tap(t, find.byTooltip('发送消息'));
      await ui.visible(t, find.textContaining('第 1 次回复', findRichText: true));
      final book = await client.read(first);
      final writer = book.agents.single;
      expect(writer.tuning.maxInput, 1024);
      expect(writer.tuning.temperatureTenths, 12);
      expect(writer.tuning.maxOutput, 256);
      expect(writer.tuning.api, isTrue);
      final reviewer = ChatAgent(
        id: 'reviewer',
        role: '校对',
        style: 'auto',
        member: Member(name: '青禾', instructions: '仅供本机使用的指令', avatar: 1),
      );
      await client.request(
        ConversationCommand(
          thread: second,
          action: ConversationAction.SAVE_AGENT,
          agent: reviewer,
        ),
      );
      Future<ChatMessage> ask(String thread, String text) async {
        final start = (await client.read(thread)).messages.length;
        await client.send(thread, text, id: client.newId());
        return until<ChatMessage>('response', () async {
          final view = await client.read(thread);
          return view.pending == 0 && view.messages.length == start + 2
              ? view.messages.last
              : null;
        }, seconds: 100);
      }

      final failed = await ask(first, '字' * 1200);
      expect(failed.state, ChatState.REPLY_FAILED);
      expect(failed.text, contains('输入上限'));
      final ok = await ask(second, '校对标题。');
      expect(ok.state, ChatState.POSTED);
      expect(ok.text, contains('第 2 次回复'));
      await rotate();
      await until<bool>('model refresh', () async {
        final fresh = await client.read(first);
        return fresh.modelOptions.api.name == 'changed-model' ? true : null;
      });
      final stale = writer.deepCopy()..role = '不应更新';
      await expectLater(
        client.request(
          ConversationCommand(
            thread: first,
            action: ConversationAction.SAVE_AGENT,
            agent: stale,
            editTuning: true,
          ),
        ),
        throwsA(isA<ChatFailure>()),
      );
      final fallback = await ask(first, '再次核对名字。');
      expect(fallback.state, ChatState.POSTED);
      expect(fallback.text, contains('第 3 次回复'));
      if (local) {
        final pinned = book.modelOptions.local.initial.deepCopy()
          ..temperatureTenths = 1
          ..maxOutput = 128
          ..maxInput = 512;
        final updated = writer.deepCopy()
          ..backend = ChatBackend.DEVICE_GGUF
          ..tuning = pinned;
        await client.request(
          ConversationCommand(
            thread: first,
            action: ConversationAction.SAVE_AGENT,
            agent: updated,
            editTuning: true,
          ),
        );
        // The assertion checks the route after an API-to-local switch,
        // independently of the small model's arithmetic on unrelated history.
        final result = await ask(first, '只输出下面两个字，不加标点和解释。山茶');
        expect(result.state, ChatState.POSTED);
        expect(result.text.trim(), '山茶');
        final tooLong = await ask(first, '字' * 1200);
        expect(tooLong.state, ChatState.REPLY_FAILED);
        expect(tooLong.text, contains('输入上限'));
      }
    },
  );
}
