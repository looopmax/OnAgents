import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/settings/model_settings_page.dart';

class _MissingProvider extends Fake implements File {
  @override
  Future<bool> exists() async => false;
}

final class _TestFiles extends IOOverrides {
  @override
  File createFile(String path) => path.endsWith('model-provider.json')
      ? _MissingProvider()
      : super.createFile(path);
}

void main() {
  for (final size in [const Size(320, 640), const Size(1200, 820)]) {
    testWidgets('presets and window-local drafts at $size', (t) async {
      final old = IOOverrides.current;
      IOOverrides.global = _TestFiles();
      addTearDown(() => IOOverrides.global = old);
      await t.binding.setSurfaceSize(size);
      addTearDown(() => t.binding.setSurfaceSize(null));
      final draft = ModelEditorDraft();
      Future<void> open(ModelEditorDraft scope) async {
        await t.pumpWidget(MaterialApp(home: ModelSettingsPage(draft: scope)));
        await t.pumpAndSettle();
      }

      String field(int i) => t
          .widget<TextFormField>(find.byType(TextFormField).at(i))
          .controller!
          .text;
      await open(draft);
      for (final (name, url, model) in [
        ('DeepSeek', 'https://api.deepseek.com/v1', 'deepseek-chat'),
        ('Moonshot', 'https://api.moonshot.cn/v1', 'moonshot-v1-8k'),
        ('OpenAI', 'https://api.openai.com/v1', 'gpt-4o-mini'),
        ('Ollama 本机', 'http://127.0.0.1:11434/v1', 'qwen2.5:7b'),
      ]) {
        await t.enterText(find.byType(TextFormField).at(1), 'temporary');
        await t.ensureVisible(find.text(name));
        await t.pumpAndSettle();
        await t.tap(find.text(name));
        await t.pumpAndSettle();
        expect(field(0), url);
        expect(field(1), isEmpty);
        expect(field(2), model);
      }
      await t.enterText(find.byType(TextFormField).at(1), 'temporary');
      await t.enterText(find.byType(TextFormField).at(2), 'custom-model');
      await t.pumpWidget(const SizedBox());
      await open(draft);
      expect(field(2), 'custom-model');
      expect(field(1), isEmpty);
      await t.enterText(find.byType(TextFormField).at(1), 'temporary');
      await t.enterText(
        find.byType(TextFormField).first,
        'https://example.org/v1',
      );
      expect(field(1), isEmpty);
      await t.pumpWidget(const SizedBox());
      await open(ModelEditorDraft());
      expect(field(2), 'gpt-4o-mini');
    });
  }
}
