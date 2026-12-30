import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:onagents_platform/src/auth/github_auth.dart';
import 'package:onagents_platform/src/auth/native_auth.dart';
import 'package:onagents_platform/src/auth/supabase.dart';

const _anon = 'sb_publishable_desktop_recreation_test';
const _user = {
  'id': 'shared-github-user',
  'app_metadata': {'provider': 'github'},
  'identities': [
    {'provider': 'github'},
  ],
  'user_metadata': {'user_name': 'fixture', 'full_name': 'Local Fixture'},
};

void main() {
  test(
    'DesktopAuth same-directory recreation restores and logs out per device',
    () async {
      final root = await Directory.systemTemp.createTemp('oa-desktop-restart-');
      addTearDown(() => root.delete(recursive: true));

      final codes = <String, String>{};
      final active = <String>{};
      final refresh = <String, String>{};
      var nextCode = 0;
      var nextToken = 0;
      var exchanges = 0;
      var verifications = 0;
      var logouts = 0;
      final requests = <http.Request>[];

      Future<http.Response> handler(http.Request request) async {
        requests.add(request);
        if (request.headers['apikey'] != _anon) {
          return http.Response('{}', 403);
        }
        if (request.method == 'POST' && request.url.path == '/auth/v1/token') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final code = body['auth_code'];
          final verifier = body['code_verifier'];
          final challenge = verifier is String
              ? base64UrlEncode(
                  sha256.convert(utf8.encode(verifier)).bytes,
                ).replaceAll('=', '')
              : '';
          if (body['grant_type'] != null ||
              !codes.containsKey(code) ||
              codes.remove(code) != challenge) {
            return http.Response('{}', 401);
          }
          exchanges++;
          nextToken++;
          final access = 'access-$nextToken';
          final nextRefresh = 'refresh-$nextToken';
          active.add(access);
          refresh[nextRefresh] = access;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'access_token': access,
                'refresh_token': nextRefresh,
                'expires_in': 3600,
                'user': _user,
              }),
            ),
            200,
          );
        }
        if (request.method == 'GET' && request.url.path == '/auth/v1/user') {
          final bearer = request.headers['Authorization'] ?? '';
          final access = bearer.startsWith('Bearer ')
              ? bearer.substring('Bearer '.length)
              : '';
          if (!active.contains(access)) return http.Response('{}', 401);
          verifications++;
          return http.Response.bytes(utf8.encode(jsonEncode(_user)), 200);
        }
        if (request.method == 'POST' && request.url.path == '/auth/v1/logout') {
          final bearer = request.headers['Authorization'] ?? '';
          final access = bearer.startsWith('Bearer ')
              ? bearer.substring('Bearer '.length)
              : '';
          if (request.url.queryParameters['scope'] != 'local' ||
              !active.remove(access)) {
            return http.Response('{}', 401);
          }
          refresh.removeWhere((_, value) => value == access);
          logouts++;
          return http.Response('', 204);
        }
        return http.Response('{}', 404);
      }

      Future<int> port() async {
        final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final value = socket.port;
        await socket.close();
        return value;
      }

      Future<GitHubLogin> desktopLogin(Directory home) async {
        final native = DesktopAuth(
          directory: home,
          port: await port(),
          launch: (url) async {
            nextCode++;
            final code = 'desktop-code-$nextCode';
            codes[code] = url.queryParameters['code_challenge']!;
            final callback = Uri.parse(
              url.queryParameters['redirect_to'] as String,
            ).replace(queryParameters: {'code': code});
            final response = await http
                .get(callback)
                .timeout(const Duration(seconds: 3));
            if (response.statusCode != HttpStatus.ok) {
              throw StateError('local callback failed');
            }
          },
        );
        expect(native.hostRefreshes, isTrue);
        final auth = GitHubLogin(
          platform: native,
          timeout: const Duration(seconds: 5),
          loadProject: () async => AuthProject('http://127.0.0.1:54321', _anon),
          client: MockClient(handler),
        );
        addTearDown(auth.dispose);
        return auth;
      }

      final firstHome = Directory('${root.path}/device-one');
      final first = await desktopLogin(firstHome);
      final started = requests.length;
      await first.signIn();
      expect(first.account?.id, 'shared-github-user');
      expect(exchanges, 1);
      final firstDisk = await first.platform.read();
      expect(firstDisk?['user_id'], 'shared-github-user');
      expect(
        requests
            .skip(started)
            .where(
              (request) => request.url.queryParameters['grant_type'] == 'pkce',
            ),
        hasLength(1),
      );
      final restarted = await desktopLogin(firstHome);
      expect(await restarted.restore(), isTrue);
      expect(restarted.account?.id, 'shared-github-user');
      expect(exchanges, 1);
      expect(verifications, 1);

      final secondHome = Directory('${root.path}/device-two');
      final second = await desktopLogin(secondHome);
      await second.signIn();
      expect(exchanges, 2);
      expect(
        (await restarted.platform.read())!['access_token'],
        isNot((await second.platform.read())!['access_token']),
      );

      await restarted.signOut();
      expect(
        await File('${firstHome.path}/supabase-account.json').exists(),
        isFalse,
      );
      expect(logouts, 1);
      final secondRestarted = await desktopLogin(secondHome);
      expect(await secondRestarted.restore(), isTrue);
      expect(secondRestarted.account?.id, 'shared-github-user');
      expect(exchanges, 2);
      expect(verifications, 2);

      await secondRestarted.signOut();
      expect(
        await File('${secondHome.path}/supabase-account.json').exists(),
        isFalse,
      );
      expect(logouts, 2);
    },
  );
}
