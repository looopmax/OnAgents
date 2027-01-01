import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_platform/src/model_catalog.dart';
import 'package:onagents_platform/src/model_settings.dart';

void main() {
  late HttpServer server;
  late String origin;
  const secret = 'test-only-token';

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    origin = 'http://127.0.0.1:${server.port}';
  });

  tearDown(() => server.close(force: true));

  Future<List<String>> fetch(String url, {String key = secret}) =>
      fetchProviderModels(
        ModelProviderSettings(
          baseUrl: url,
          apiKey: key,
          model: '',
          timeoutSecs: 5,
        ),
      );

  test('uses the chat base, bearer auth, and real unique IDs', () async {
    final paths = <String>[];
    server.listen((request) async {
      expect(request.method, 'GET');
      paths.add(request.uri.path);
      expect(request.headers.value('authorization'), 'Bearer $secret');
      request.response.write(
        jsonEncode({
          'data': [
            {'id': 'z:model'},
            {'id': ' a/b '},
            {'id': 'a/b'},
            {'id': 'x\ny'},
            {'id': secret},
            {'id': ''},
            {'id': 3},
            null,
          ],
        }),
      );
      await request.response.close();
    });
    for (final path in ['', '/custom/v2/', '/gateway/chat/completions/']) {
      expect(await fetch('$origin$path'), ['a/b', 'z:model']);
    }
    expect(paths, ['/v1/models', '/custom/v2/models', '/gateway/models']);
  });

  test('local provider does not require a key', () async {
    server.listen((request) async {
      expect(request.headers.value('authorization'), isNull);
      request.response.write('{"data":[{"id":"local:latest"}]}');
      await request.response.close();
    });
    expect(await fetch('$origin/v1', key: ''), ['local:latest']);
  });

  test('rejects invalid base URLs before sending credentials', () async {
    server.listen((request) => fail('unexpected network request'));
    for (final url in [
      'file:///tmp',
      '',
      '$origin?key=$secret',
      '$origin#x',
      origin.replaceFirst('://', '://user:$secret@'),
    ]) {
      await expectLater(fetch(url), throwsA(isA<ModelCatalogException>()));
    }
  });

  test('never follows redirects or exposes provider errors', () async {
    var count = 0;
    server.listen((request) async {
      count++;
      final status = int.parse(request.uri.pathSegments.first);
      request.response.statusCode = status;
      if (status == 302) {
        request.response.headers.set('location', '$origin/401/models');
      }
      request.response.write(secret);
      await request.response.close();
    });
    for (final status in [302, 401, 403, 404, 429, 500]) {
      await expectLater(
        fetch('$origin/$status'),
        throwsA(
          isA<ModelCatalogException>()
              .having((e) => e.message, 'status', contains('HTTP $status'))
              .having((e) => e.toString(), 'redacted', isNot(contains(secret))),
        ),
      );
    }
    expect(count, 6);
  });

  test('429 distinguishes model discovery and uses only the origin', () async {
    server.listen((request) async {
      request.response.statusCode = 429;
      request.response.headers.set('retry-after', '15');
      request.response.write('private provider error $secret');
      await request.response.close();
    });
    final settings = ModelProviderSettings(
      providerName: '上海中转',
      baseUrl: '$origin/custom/$secret',
      apiKey: secret,
      model: 'not-selected',
    );
    await expectLater(
      fetchProviderModels(settings),
      throwsA(
        isA<ModelCatalogException>().having(
          (e) => e.message,
          'safe local context',
          '获取模型列表失败（HTTP 429）。请求过于频繁，请稍后重试。\n'
              '服务商：上海中转\n服务地址：$origin\n操作：获取模型列表\n建议重试：15 秒后',
        ),
      ),
    );
  });

  test('rejects malformed, empty and oversized catalog responses', () async {
    final bodies = [
      'bad JSON',
      '{}',
      '{"data":[]}',
      'a' * (4 * 1024 * 1024 + 1),
    ];
    server.listen((request) async {
      request.response.write(bodies[int.parse(request.uri.pathSegments.first)]);
      await request.response.close();
    });
    for (var i = 0; i < bodies.length; i++) {
      await expectLater(
        fetch('$origin/$i'),
        throwsA(isA<ModelCatalogException>()),
      );
    }
  });

  test('applies total timeout to a stalled response', () async {
    server.listen((request) {
      request.response.write('{"data":');
      request.response.flush();
    });
    await expectLater(
      fetch(origin),
      throwsA(
        isA<ModelCatalogException>().having(
          (e) => e.message,
          'timeout',
          contains('超时'),
        ),
      ),
    );
  });
}
