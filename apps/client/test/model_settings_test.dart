import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_platform/onagents_platform.dart';

void main() {
  test('ModelProviderSettings json keys and chatUrl normalization', () {
    final s = ModelProviderSettings(
      baseUrl: 'https://api.deepseek.com',
      apiKey: 'k',
      model: 'm',
    );
    final j = s.toJson();
    expect(j.containsKey('api_key'), isFalse);
    expect(j['base_url'], 'https://api.deepseek.com');
    expect(j['max_tokens'], 1024);
    expect(s.chatUrl, 'https://api.deepseek.com/v1/chat/completions');
    final back = ModelProviderSettings.fromJson(j);
    expect(back.model, 'm');
    expect(back.chatUrl, s.chatUrl);
  });

  test(
    'save and load writes 0600 atomic model-provider.json in Host dir',
    () async {
      final tmp = Directory.systemTemp.createTempSync('model-cfg-test-');
      try {
        final s = ModelProviderSettings(
          baseUrl: 'http://127.0.0.1:9/v1',
          apiKey: 'secret-key',
          model: 'model-x',
          temperature: 0.3,
          maxTokens: 512,
          timeoutSecs: 60,
        );
        final err = await saveModelProviderSettings(
          s,
          dataDirOverride: tmp.path,
        );
        expect(err, isNull);
        final file = File('${tmp.path}/model-provider.json');
        expect(file.statSync().mode & 511, 384);
        final loaded = await loadModelProviderSettings(
          dataDirOverride: tmp.path,
        );
        expect(loaded.model, 'model-x');
        expect(loaded.apiKey, 'secret-key');
        expect(loaded.temperature, 0.3);
        expect(loaded.maxTokens, 512);
        expect(loaded.timeoutSecs, 60);

        expect(
          await removeModelProviderSettings(dataDirOverride: tmp.path),
          isNull,
        );
        expect(file.existsSync(), isFalse);
        final blankKey = ModelProviderSettings(
          baseUrl: 'https://x/v1',
          apiKey: '',
          model: 'm',
        );
        final err2 = await saveModelProviderSettings(
          blankKey,
          dataDirOverride: tmp.path,
        );
        expect(err2, isNotNull);
      } finally {
        tmp.deleteSync(recursive: true);
      }
    },
  );

  test(
    'HTTP 429 describes the attempted provider and model, not the current edit',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final origin = 'http://127.0.0.1:${server.port}';
      final settings = ModelProviderSettings(
        providerName: '本机网关',
        baseUrl: '$origin/private-route/v1',
        apiKey: 'secret-token',
        model: 'org/demo:1',
      );
      server.listen((request) async {
        await request.drain<void>();
        settings.model = 'another-model';
        settings.baseUrl = 'https://another.invalid';
        request.response.statusCode = 429;
        request.response.headers.set('retry-after', '45');
        request.response.write('raw error secret-token');
        await request.response.close();
      });
      final result = await testOpenAiModelConnection(settings);
      expect(result['ok'], isFalse);
      expect(result['status'], 429);
      expect(
        result['message'],
        '模型接口返回 HTTP 429。模型接口限流，请稍后重试或查看服务额度。\n'
        '服务商：本机网关\n服务地址：$origin\n模型：org/demo:1\n建议重试：45 秒后',
      );
    },
  );

  test(
    '429 suppresses credential echoes, forged lines and unsafe headers',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final origin = 'http://127.0.0.1:${server.port}';
      server.listen((request) async {
        await request.drain<void>();
        request.response.statusCode = 429;
        request.response.headers.set('retry-after', 'secret-token');
        await request.response.close();
      });
      final result = await testOpenAiModelConnection(
        ModelProviderSettings(
          providerName: 'gateway\n服务地址：forged',
          baseUrl: '$origin/private/secret-token',
          apiKey: 'secret-token',
          model: 'org/secret-token',
        ),
      );
      expect(
        result['message'],
        '模型接口返回 HTTP 429。模型接口限流，请稍后重试或查看服务额度。\n'
        '服务商：127.0.0.1\n服务地址：$origin\n模型：已隐藏',
      );
    },
  );

  test(
    'testOpenAiModelConnection sends real OpenAI chat completions request',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      String? seenAuth;
      String? seenModel;
      var sawCleanMessages = false;
      final sub = server.listen((HttpRequest req) async {
        if (req.method == 'GET' && req.uri.path == '/v1/models') {
          expect(req.headers.value('authorization'), 'Bearer k-test');
          req.response.headers.contentType = ContentType.json;
          req.response.write('{"data":[{"id":"org/test-model"}]}');
        } else if (req.method == 'POST' &&
            req.uri.path == '/v1/chat/completions') {
          seenAuth = req.headers.value('authorization');
          final body =
              jsonDecode(await utf8.decoder.bind(req).join())
                  as Map<String, dynamic>;
          expect(body.containsKey('providers'), isFalse);
          expect(jsonEncode(body), isNot(contains('inactive-key')));
          seenModel = body['model'] as String?;
          final msgs = body['messages'] as List;
          sawCleanMessages = msgs.isNotEmpty && msgs.first['role'] == 'user';
          final streamFlag = body['stream'];
          expect(streamFlag, isTrue);
          req.response.statusCode = 200;
          req.response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          String sseDelta(String content) =>
              'data: ${jsonEncode({
                'choices': [
                  {
                    'delta': {'content': content},
                  },
                ],
              })}\n\n';
          req.response.write(sseDelta('正'));
          await req.response.flush();
          req.response.write(sseDelta('常'));
          req.response.write('data: [DONE]\n\n');
        } else {
          req.response.statusCode = 401;
          req.response.write('{"error":{"message":"invalid api key"}}');
        }
        await req.response.close();
      });
      try {
        final s = ModelProviderSettings(
          baseUrl: 'http://127.0.0.1:${server.port}/v1',
          apiKey: 'k-test',
          model: '',
        );
        s.model = (await fetchProviderModels(s)).single;
        final active = ModelProviderSettings(
          apiKey: 'inactive-key',
        ).editProvider(-1, s, activate: true);
        final r = await testOpenAiModelConnection(active);
        expect(r['ok'], isTrue, reason: '${r['message']}');
        expect(r['message'], '正常');
        expect(seenAuth, 'Bearer k-test');
        expect(seenModel, 'org/test-model');
        expect(sawCleanMessages, isTrue);

        final bad = ModelProviderSettings(
          baseUrl: 'http://127.0.0.1:${server.port}/other',
          apiKey: 'k-test',
          model: 'test-model',
        );
        final r2 = await testOpenAiModelConnection(bad);
        expect(r2['ok'], isFalse);
      } finally {
        await sub.cancel();
        await server.close(force: true);
      }
    },
  );
}
