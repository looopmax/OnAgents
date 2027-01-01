import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/settings/model_settings_page.dart';
import 'package:onagents_platform/onagents_platform.dart';

ModelProviderSettings first() => ModelProviderSettings.fromJson({
  'base_url': 'https://one.invalid/v1',
  'api_key': 'key-one',
  'model': 'first',
});
ModelProviderSettings second() => ModelProviderSettings(
  providerName: 'Second',
  baseUrl: 'https://two.invalid/v1',
  apiKey: 'key-two',
  model: 'second',
  maxTokens: 2048,
  temperature: 1.1,
  timeoutSecs: 55,
);

void main() {
  test(
    'legacy record, add, select, local switch and delete preserve each key',
    () async {
      final temp = await Directory.systemTemp.createTemp('provider-');
      addTearDown(() => temp.delete(recursive: true));
      Future<ModelProviderSettings> roundTrip(
        ModelProviderSettings value,
      ) async {
        expect(
          await saveModelProviderSettings(value, dataDirOverride: temp.path),
          isNull,
        );
        final raw =
            jsonDecode(
                  await File('${temp.path}/model-provider.json').readAsString(),
                )
                as Map;
        for (final p in raw['providers'] as List) {
          expect(
            p.keys,
            unorderedEquals([
              'provider_name',
              'base_url',
              'model',
              'api_key',
              'max_tokens',
              'timeout_secs',
              'temperature',
            ]),
          );
        }
        final loaded = await loadModelProviderSettings(
          dataDirOverride: temp.path,
        );
        expect(jsonEncode(loaded), isNot(contains('key-')));
        return loaded;
      }

      var a = await roundTrip(
        first().editProvider(-1, second(), activate: false),
      );
      expect(a.apiKey, 'key-one');
      expect(a.providers.single.apiKey, 'key-two');
      a = await roundTrip(
        a.editProvider(1, a.providers.single, activate: true),
      );
      expect(a.apiKey, 'key-two');
      expect(a.model, 'second');
      expect(a.maxTokens, 2048);
      expect(a.providers.single.apiKey, 'key-one');
      a = await roundTrip(
        a.withProviders(a.providers, selectedMode: 'local_gguf'),
      );
      expect(a.mode, 'local_gguf');
      expect(a.providers.single.model, 'first');
      a = await roundTrip(a.withProviders([]));
      expect(a.providers, isEmpty);
      expect(a.apiKey, 'key-two');
    },
  );

  testWidgets(
    'fetch uses selected credentials, search is local and manual ID survives failure',
    (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final seen = <ModelProviderSettings>[];
      await t.pumpWidget(
        MaterialApp(
          home: ModelSettingsPage(
            load: () async =>
                first().editProvider(-1, second(), activate: false),
            fetch: (s) async {
              seen.add(s);
              if (seen.length > 1) throw const ModelCatalogException('请检查网络');
              return ['different', 'org/new-model'];
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await t.ensureVisible(finder);
        await t.pumpAndSettle();
        await t.tap(finder);
        await t.pumpAndSettle();
      }

      await tap(find.byType(DropdownButton<int>));
      await tap(find.text('Second · second').last);
      expect(seen, isEmpty);
      await tap(find.text('获取模型列表'));
      expect(seen.single.baseUrl, 'https://two.invalid/v1');
      expect(seen.single.providerName, 'Second');
      expect(seen.single.apiKey, 'key-two');
      await t.enterText(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(TextField),
        ),
        'NEW',
      );
      await t.pumpAndSettle();
      expect(find.text('different'), findsNothing);
      await tap(find.text('org/new-model'));
      await tap(find.text('获取模型列表'));
      expect(find.text('请检查网络'), findsOneWidget);
      expect(find.text('org/new-model'), findsOneWidget);
      expect(seen.length, 2);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('new provider never inherits a key', (t) async {
    await t.pumpWidget(
      MaterialApp(home: ModelSettingsPage(load: () async => first())),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('添加服务商'));
    await t.pumpAndSettle();
    final field = t.widget<TextField>(find.widgetWithText(TextField, '接口密钥'));
    expect(field.controller!.text, isEmpty);
    expect(find.text('只保存配置，保留当前接口。'), findsOneWidget);
  });
}
