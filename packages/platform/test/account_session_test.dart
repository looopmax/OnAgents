import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_platform/onagents_platform.dart';

String _jwt(Map<String, dynamic> payload) {
  String enc(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return '${enc({'alg': 'HS256'})}.${enc(payload)}.sig';
}

void main() {
  test('session JSON, email claim and URL policy', () {
    final token = _jwt({'email': 'lin@example.com', 'sub': 'user-1'});
    final session = SupabaseSession(
      supabaseUrl: 'https://demo.supabase.co',
      anonKey: 'sb_publishable_test',
      refreshToken: 'refresh-token',
      accessToken: token,
      expiresAt: 1900000000,
      userId: 'user-1',
    );
    expect(session.email, 'lin@example.com');
    final json = session.toJson();
    expect(json.keys, [
      'supabase_url',
      'anon_key',
      'refresh_token',
      'access_token',
      'expires_at',
      'user_id',
    ]);
    final copy = SupabaseSession.fromJson(json);
    expect(copy.userId, 'user-1');
    expect(copy.email, 'lin@example.com');

    expect(allowedSupabaseUrl('https://abc.supabase.co'), isTrue);
    expect(allowedSupabaseUrl('http://127.0.0.1:54321'), isTrue);
    expect(allowedSupabaseUrl('http://localhost:54321'), isTrue);
    expect(allowedSupabaseUrl('http://[::1]:54321'), isTrue);
    expect(allowedSupabaseUrl('http://example.com'), isFalse);
    expect(allowedSupabaseUrl('not a url'), isFalse);
  });

  test('password and refresh-token login against local HTTP server', () async {
    String? seenKey;
    String? seenGrant;
    Map<String, dynamic>? seenBody;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final token = _jwt({'email': 'lin@example.com'});
    server.listen((request) async {
      seenKey = request.headers.value('apikey');
      seenGrant = request.uri.queryParameters['grant_type'];
      seenBody =
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>;
      if (request.uri.path != '/auth/v1/token') {
        request.response.statusCode = 404;
      } else if (seenBody?['password'] == 'wrong') {
        request.response.statusCode = 400;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({'error_description': 'Invalid login credentials'}),
        );
      } else {
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'access_token': token,
            'refresh_token': 'refresh-1',
            'expires_in': 3600,
            'user': {'id': 'user-1', 'email': 'lin@example.com'},
          }),
        );
      }
      await request.response.close();
    });
    try {
      final url = 'http://127.0.0.1:${server.port}/';
      final ok = await loginSupabase(
        url: url,
        anonKey: 'sb_publishable_local',
        email: 'lin@example.com',
        password: 'secret',
      );
      expect(ok.ok, isTrue, reason: ok.error);
      expect(seenKey, 'sb_publishable_local');
      expect(seenGrant, 'password');
      expect(seenBody?['email'], 'lin@example.com');
      expect(seenBody?['password'], 'secret');
      expect(ok.session!.supabaseUrl, 'http://127.0.0.1:${server.port}');
      expect(ok.session!.userId, 'user-1');
      expect(ok.session!.email, 'lin@example.com');
      expect(ok.session!.refreshToken, 'refresh-1');
      expect(ok.session!.expired, isFalse);

      final refreshed = await loginSupabase(
        url: url,
        anonKey: 'sb_publishable_local',
        refreshToken: 'old-refresh',
      );
      expect(refreshed.ok, isTrue, reason: refreshed.error);
      expect(seenGrant, 'refresh_token');
      expect(seenBody?['refresh_token'], 'old-refresh');

      final bad = await loginSupabase(
        url: url,
        anonKey: 'sb_publishable_local',
        email: 'lin@example.com',
        password: 'wrong',
      );
      expect(bad.ok, isFalse);
      expect(bad.status, 400);
      expect(bad.error, contains('HTTP 400'));
      expect(bad.error, contains('Invalid login credentials'));
      expect(bad.error, isNot(contains('wrong')));

      final badUrl = await loginSupabase(
        url: 'http://example.com',
        anonKey: 'k',
        email: 'a@b.c',
        password: 'p',
      );
      expect(badUrl.ok, isFalse);
      expect(badUrl.error, contains('HTTPS'));
    } finally {
      await server.close(force: true);
    }
  });

  test('save, load, permission check and clear session file', () async {
    final tmp = Directory.systemTemp.createTempSync('oa-account-test-');
    try {
      final session = SupabaseSession(
        supabaseUrl: 'https://demo.supabase.co/',
        anonKey: 'sb_publishable_test',
        refreshToken: 'refresh-1',
        accessToken: _jwt({'email': 'lin@example.com'}),
        expiresAt: DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
        userId: 'user-1',
      );
      expect(
        await saveSupabaseSession(session, dataDirOverride: tmp.path),
        isNull,
      );
      final file = File('${tmp.path}/supabase-account.json');
      expect(file.existsSync(), isTrue);
      expect(file.statSync().mode & 0x3f, 0);
      expect(tmp.statSync().mode & 0x3f, 0);
      final saved = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      expect(saved['supabase_url'], 'https://demo.supabase.co');
      expect(saved['refresh_token'], 'refresh-1');

      final loaded = await loadSupabaseSession(dataDirOverride: tmp.path);
      expect(loaded, isNotNull);
      expect(loaded!.userId, 'user-1');
      expect(loaded.email, 'lin@example.com');
      expect(loaded.expiresAt, session.expiresAt);

      Process.runSync('chmod', ['644', file.path]);
      expect(await loadSupabaseSession(dataDirOverride: tmp.path), isNull);
      Process.runSync('chmod', ['600', file.path]);
      expect(await loadSupabaseSession(dataDirOverride: tmp.path), isNotNull);

      expect(await clearSupabaseSession(dataDirOverride: tmp.path), isNull);
      expect(file.existsSync(), isFalse);
      expect(await loadSupabaseSession(dataDirOverride: tmp.path), isNull);
      expect(await clearSupabaseSession(dataDirOverride: tmp.path), isNull);
    } finally {
      tmp.deleteSync(recursive: true);
    }
  });

  test('refuses symlink session path', () async {
    if (Platform.isWindows) return;
    final tmp = Directory.systemTemp.createTempSync('oa-account-link-');
    try {
      final target = File('${tmp.path}/target.json')..writeAsStringSync('{}');
      final path = '${tmp.path}/supabase-account.json';
      Link(path).createSync(target.path);
      final err = await saveSupabaseSession(
        SupabaseSession(
          supabaseUrl: 'https://demo.supabase.co',
          anonKey: 'k',
          refreshToken: 'r',
          accessToken: 'a',
          expiresAt: 1,
          userId: 'u',
        ),
        dataDirOverride: tmp.path,
      );
      expect(err, contains('不是普通文件'));
    } finally {
      tmp.deleteSync(recursive: true);
    }
  });
}
