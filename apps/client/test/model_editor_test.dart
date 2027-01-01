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

      Finder input(String label) => find.widgetWithText(TextField, label);
      String field(String label) =>
          t.widget<TextField>(input(label)).controller!.text;
      await open(draft);
      for (final (name, url) in [
        ('DeepSeek', 'https://api.deepseek.com/v1'),
        ('Moonshot', 'https://api.moonshot.cn/v1'),
        ('OpenAI', 'https://api.openai.com/v1'),
        ('Ollama 本机', 'http://127.0.0.1:11434/v1'),
      ]) {
        await t.enterText(input('接口密钥'), 'temporary');
        await t.ensureVisible(find.text(name));
        await t.pumpAndSettle();
        await t.tap(find.text(name));
        await t.pumpAndSettle();
        expect(field('服务地址'), url);
        expect(field('接口密钥'), name == 'Ollama 本机' ? 'ollama' : '');
        expect(field('模型名称'), isEmpty);
        expect(find.text('获取模型列表'), findsOneWidget);
      }
      await t.enterText(input('接口密钥'), 'temporary');
      await t.enterText(input('模型名称'), 'custom-model');
      await t.pumpWidget(const SizedBox());
      await open(draft);
      expect(field('模型名称'), 'custom-model');
      expect(field('接口密钥'), isEmpty);
      await t.enterText(input('接口密钥'), 'temporary');
      await t.enterText(input('服务地址'), 'https://example.org/v1');
      expect(field('接口密钥'), isEmpty);
      await t.pumpWidget(const SizedBox());
      await open(ModelEditorDraft());
      expect(field('模型名称'), isEmpty);
    });
  }
}
