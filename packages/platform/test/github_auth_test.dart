import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:onagents_platform/src/auth/github_auth.dart';
import 'package:onagents_platform/src/auth/native_auth.dart';
import 'package:onagents_platform/src/auth/supabase.dart';

final project = AuthProject('https://test.invalid', 'sb_publishable_test');
Json user({String id = 'one', String provider = 'github'}) => {
  'id': id,
  'app_metadata': {'provider': provider},
  'user_metadata': {
    'provider': 'github',
    'user_name': 'oak',
    'full_name': '青禾',
  },
};
Json token({String id = 'one', String provider = 'github'}) => {
  'access_token': 'access',
  'refresh_token': 'refresh',
  'expires_in': 3600,
  'provider_token': 'private-github-token',
  'user': user(id: id, provider: provider),
};

class MemoryAuth extends NativeAuth {
  @override
  final redirect = Uri.parse('dev.looopmax.onagents://auth/callback');
  @override
  bool hostRefreshes = false;
  Json? stored;
  Json? pending;
  bool failPendingCleanup = false;
  bool failRemoval = false;
  Future<void> Function()? beforeWrite;
  ({Json pending, Uri callback})? recovered;
  var opened = Completer<Uri>();
  var result = Completer<Uri>();

  @override
  Future<Uri> authorize(Uri url) async {
    opened.complete(url);
    return result.future;
  }

  @override
  Future<void> cancel() async {
    if (opened.isCompleted && !result.isCompleted) {
      result.completeError(AuthProblem.cancelled);
    }
  }

  @override
  Future<Json?> read() async => stored;
  @override
  Future<void> save(Json? value) async {
    if (value == null && failRemoval) throw AuthProblem.storage;
    if (value != null) await beforeWrite?.call();
    stored = value;
  }

  @override
  Future<void> remember(Json? value) async {
    if (value == null && failPendingCleanup) throw AuthProblem.storage;
    pending = value;
  }

  @override
  Future<({Json pending, Uri callback})?> recover() async => recovered;
}

// The method-channel double needs a Flutter binding. Exercise real loopback
// sockets while all Supabase traffic remains on the injected MockClient.
class _LocalAuthBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

void main() {
  _LocalAuthBinding();
  late MemoryAuth platform;
  late List<http.Request> calls;
  late Future<http.Response> Function(http.Request request) handler;

  GitHubLogin login({NativeAuth? native, Duration? timeout}) {
    final auth = GitHubLogin(
      platform: native ?? platform,
      timeout: timeout ?? const Duration(minutes: 5),
      loadProject: () async => project,
      client: MockClient((request) async {
        calls.add(request);
        return handler(request);
      }),
    );
    addTearDown(auth.dispose);
    return auth;
  }

  setUp(() {
    platform = MemoryAuth();
    calls = [];
    handler = (request) async =>
        http.Response.bytes(utf8.encode(jsonEncode(token())), 200);
  });

  test('rejects secret keys, untrusted origins and non-local plain HTTP', () {
    for (final url in [
      'http://example.org',
      'https://example.org/other',
      'https://user@example.org',
      'https://example.org?key=1',
      'https://example.org/#x',
    ]) {
      expect(
        () => AuthProject(url, project.key),
        throwsA(AuthProblem.unavailable),
      );
    }
    expect(
      () => AuthProject('https://example.org', 'sb_secret_x'),
      throwsA(AuthProblem.unavailable),
    );
    expect(
      AuthProject('http://127.0.0.1:54321', project.key).origin.port,
      54321,
    );
  });

  test(
    'only GitHub, PKCE S256, no browser credential, no GitHub token on disk',
    () async {
      final auth = login();
      expect(await auth.restore(), isFalse);
      final signingIn = auth.signIn();
      final url = await platform.opened.future;
      expect(url.path, '/auth/v1/authorize');
      expect(url.origin, project.origin.origin);
      expect(url.queryParameters['provider'], 'github');
      expect(url.queryParameters['redirect_to'], platform.redirect.toString());
      expect(url.queryParameters['code_challenge_method'], 's256');
      expect(url.toString(), isNot(contains(project.key)));
      expect(
        url.toString(),
        isNot(contains(platform.pending!['verifier'] as String)),
      );
      await expectLater(auth.signIn(), throwsA(AuthProblem.cancelled));
      platform.result.complete(
        platform.redirect.replace(query: 'code=one-time-code'),
      );
      await signingIn;
      final exchange = calls.single;
      expect(exchange.method, 'POST');
      expect(
        exchange.url.toString(),
        'https://test.invalid/auth/v1/token?grant_type=pkce',
      );
      expect(exchange.headers['apikey'], project.key);
      final body = jsonDecode(exchange.body) as Json;
      expect(body['auth_code'], 'one-time-code');
      final digest = sha256.convert(
        utf8.encode(body['code_verifier'] as String),
      );
      expect(
        base64UrlEncode(digest.bytes).replaceAll('=', ''),
        url.queryParameters['code_challenge'],
      );
      expect(auth.account!.name, '青禾');
      expect(platform.pending, isNull);
      expect(platform.stored!['provider'], 'github');
      expect(
        platform.stored!.keys,
        unorderedEquals([
          'provider',
          'user_id',
          'supabase_url',
          'anon_key',
          'access_token',
          'refresh_token',
          'expires_at',
        ]),
      );
      expect(
        jsonEncode(platform.stored),
        isNot(contains('private-github-token')),
      );
      await auth.signOut();
      expect(platform.stored, isNull);
      expect(calls.last.url.queryParameters, {'scope': 'local'});
      expect(calls.last.headers['Authorization'], 'Bearer access');
    },
  );

  test(
    'rejects unrelated or ambiguous return links before sending a code',
    () async {
      final api = SupabaseAuth(
        project,
        MockClient((r) async {
          calls.add(r);
          return http.Response('{}', 400);
        }),
      );
      for (final uri in [
        'https://auth/callback?code=x',
        'dev.looopmax.onagents://unauth/callback?code=x',
        'dev.looopmax.onagents://auth:555/callback?code=x',
        'dev.looopmax.onagents://auth/other?code=x',
        '${platform.redirect}?code=x&code=y',
        '${platform.redirect}?code=x#access_token=oops',
        '${platform.redirect}?access_token=z&code=x',
        '${platform.redirect}?code=',
        '${platform.redirect}?error=access_denied&code=x',
      ]) {
        await expectLater(
          api.exchange(platform.redirect, Uri.parse(uri), 'verifier'),
          throwsA(anyOf(AuthProblem.invalid, AuthProblem.denied)),
        );
      }
      expect(calls, isEmpty);
    },
  );

  test(
    'an email-only user cannot sign in by setting editable user_metadata',
    () async {
      handler = (_) async => http.Response.bytes(
        utf8.encode(jsonEncode(token(provider: 'email'))),
        200,
      );
      final auth = login();
      final signingIn = auth.signIn();
      await platform.opened.future;
      platform.result.complete(platform.redirect.replace(query: 'code=test'));
      await expectLater(signingIn, throwsA(AuthProblem.denied));
      expect(platform.stored, isNull);
    },
  );

  test('cancelling while the browser is open forgets the verifier', () async {
    final auth = login();
    final result = expectLater(auth.signIn(), throwsA(AuthProblem.cancelled));
    await platform.opened.future;
    await auth.cancel();
    await result;
    expect(platform.pending, isNull);
    expect(calls, isEmpty);
  });

  test('cleanup failure cannot leave a hidden signed-in account', () async {
    platform.failPendingCleanup = true;
    final auth = login();
    final signingIn = auth.signIn();
    await platform.opened.future;
    platform.result.complete(platform.redirect.replace(query: 'code=valid'));
    await expectLater(signingIn, throwsA(AuthProblem.storage));
    expect(calls, hasLength(1));
    expect(auth.account, isNull);
    expect(platform.stored, isNull);
    platform
      ..failPendingCleanup = false
      ..opened = Completer<Uri>()
      ..result = Completer<Uri>();
    final retry = auth.signIn();
    await platform.opened.future;
    platform.result.complete(platform.redirect.replace(query: 'code=retry'));
    await retry;
    expect(auth.account?.id, 'one');
    expect(platform.pending, isNull);
    expect(platform.stored?['user_id'], 'one');
  });

  test('cancelling while exchanging ignores late responses', () async {
    final entered = Completer<void>();
    final response = Completer<http.Response>();
    handler = (_) {
      entered.complete();
      return response.future;
    };
    final auth = login();
    final result = expectLater(auth.signIn(), throwsA(AuthProblem.cancelled));
    await platform.opened.future;
    platform.result.complete(platform.redirect.replace(query: 'code=test'));
    await entered.future;
    await auth.cancel();
    response.complete(
      http.Response.bytes(utf8.encode(jsonEncode(token())), 200),
    );
    await result;
    expect(platform.stored, isNull);
  });

  test(
    'timeout cleans up browser flow and does not persist anything',
    () async {
      final auth = login(timeout: const Duration(milliseconds: 25));
      await expectLater(auth.signIn(), throwsA(AuthProblem.timeout));
      expect(platform.pending, isNull);
      expect(platform.stored, isNull);
    },
  );

  test('cold start must have a fresh verifier bound to this project', () async {
    final pending = {
      'verifier': newVerifier(),
      'origin': project.origin.origin,
      'created': unixTime,
    };
    final callback = platform.redirect.replace(query: 'code=return');
    final auth = login();
    for (final bad in [
      {'created': unixTime - 301},
      {'origin': 'https://other.invalid'},
      {'verifier': 'short'},
    ]) {
      platform.recovered = (pending: {...pending, ...bad}, callback: callback);
      await expectLater(auth.restore(), throwsA(AuthProblem.expired));
    }
    expect(calls, isEmpty);
    platform.recovered = (pending: pending, callback: callback);
    expect(await auth.restore(), isTrue);
    expect(calls.single.url.queryParameters['grant_type'], 'pkce');
  });

  test(
    'restore checks account with Auth and rejects legacy, swapped project or user',
    () async {
      final auth = login();
      final stored = AuthSession.fromToken(token()).forDisk(project);
      platform.stored = {...stored}..remove('provider');
      expect(await auth.restore(), isFalse);
      platform.stored = {
        ...stored,
        'supabase_url': 'https://elsewhere.invalid',
      };
      await expectLater(auth.restore(), throwsA(AuthProblem.invalid));
      expect(calls, isEmpty);
      platform.stored = stored;
      handler = (_) async =>
          http.Response.bytes(utf8.encode(jsonEncode(user(id: 'other'))), 200);
      await expectLater(auth.restore(), throwsA(AuthProblem.denied));
      expect(calls.single.url.path, '/auth/v1/user');
      expect(calls.single.headers['Authorization'], 'Bearer access');
      handler = (_) async =>
          http.Response.bytes(utf8.encode(jsonEncode(user())), 200);
      expect(await auth.restore(), isTrue);
      expect(auth.account!.login, 'oak');
      final invalidation = auth.invalidations.first;
      handler = (_) async => http.Response('private response', 401);
      auth.resume();
      expect(await invalidation, AuthProblem.expired);
      expect(auth.account, isNull);
    },
  );

  test(
    'mobile refresh rotates only for the same user and logout works offline',
    () async {
      platform.stored = AuthSession(
        'one',
        'old',
        'rotating',
        unixTime - 1,
      ).forDisk(project);
      final auth = login();
      handler = (_) async =>
          http.Response.bytes(utf8.encode(jsonEncode(token(id: 'other'))), 200);
      await expectLater(auth.restore(), throwsA(AuthProblem.denied));
      expect(platform.stored!['refresh_token'], 'rotating');
      handler = (_) async =>
          http.Response.bytes(utf8.encode(jsonEncode(token())), 200);
      expect(await auth.restore(), isTrue);
      expect(calls.last.url.queryParameters, {'grant_type': 'refresh_token'});
      expect(jsonDecode(calls.last.body), {'refresh_token': 'rotating'});
      expect(platform.stored!['refresh_token'], 'refresh');
      handler = (_) async => throw const SocketException('offline');
      await auth.signOut();
      expect(platform.stored, isNull);
    },
  );

  test(
    'failed local removal still requests logout and allows cleanup retry',
    () async {
      final auth = login();
      platform.result.complete(platform.redirect.replace(query: 'code=first'));
      await auth.signIn();
      platform.failRemoval = true;
      handler = (_) async => throw const SocketException('offline');
      await expectLater(auth.signOut(), throwsA(AuthProblem.storage));
      expect(auth.account, isNull);
      expect(platform.stored, isNotNull);
      expect(calls.last.url.path, '/auth/v1/logout');
      expect(calls.last.url.queryParameters, {'scope': 'local'});
      platform.failRemoval = false;
      await auth.signOut();
      expect(platform.stored, isNull);
      expect(calls, hasLength(2));
    },
  );

  test(
    'logout removes an old session even if a racing rotation fails',
    () async {
      final auth = login();
      platform.result.complete(platform.redirect.replace(query: 'code=first'));
      await auth.signIn();
      platform.stored!['expires_at'] = unixTime + 10;
      final writing = Completer<void>();
      final release = Completer<void>();
      platform.beforeWrite = () async {
        writing.complete();
        await release.future;
        throw AuthProblem.storage;
      };
      auth.resume();
      await writing.future.timeout(const Duration(seconds: 2));
      final logout = auth.signOut();
      release.complete();
      await logout;
      expect(auth.account, isNull);
      expect(platform.stored, isNull);
      expect(calls.last.url.path, '/auth/v1/logout');
    },
  );

  group('Android browser return', () {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late Map<String, String> store;
    late Completer<Uri> opened;
    late String? callback;

    setUp(() {
      store = {};
      opened = Completer<Uri>();
      callback = null;
      messenger.setMockMethodCallHandler(AndroidAuth.channel, (call) async {
        switch (call.method) {
          case 'open':
            opened.complete(Uri.parse(call.arguments as String));
          case 'save':
            final args = call.arguments as Map<Object?, Object?>;
            final name = args['name'] as String;
            final value = args['value'] as String?;
            if (value == null) {
              store.remove(name);
            } else {
              store[name] = value;
            }
          case 'read':
            return store[call.arguments];
          case 'takeCallback':
            final uri = callback;
            callback = null;
            return uri;
          default:
            throw MissingPluginException();
        }
        return null;
      });
    });
    tearDown(() {
      messenger.setMockMethodCallHandler(AndroidAuth.channel, null);
    });

    test(
      'app links recover only with the matching encrypted pending login',
      () async {
        final native = AndroidAuth(loopback: false);
        final auth = login(native: native);
        callback = '${native.redirect}?code=unsolicited';
        expect(await auth.restore(), isFalse);
        expect(calls, isEmpty);
        store['pending'] = jsonEncode({
          'verifier': newVerifier(),
          'origin': project.origin.origin,
          'created': unixTime,
        });
        callback = '${native.redirect}?code=approved';
        expect(await auth.restore(), isTrue);
        expect(store.keys, ['session']);
        expect(calls.single.url.queryParameters['grant_type'], 'pkce');
      },
    );

    for (final denied in [false, true]) {
      test(
        'loopback, denied=$denied, isolates verifier and releases listener',
        () async {
          final socket = await ServerSocket.bind(
            InternetAddress.loopbackIPv4,
            0,
          );
          final port = socket.port;
          await socket.close();
          final native = AndroidAuth(loopback: true, port: port);
          final auth = login(native: native);
          // A pending deep link from another build cannot finish this flow.
          store['pending'] = jsonEncode({
            'verifier': newVerifier(),
            'origin': project.origin.origin,
            'created': unixTime,
          });
          callback = 'dev.looopmax.onagents://auth/callback?code=stale';
          expect(await auth.restore(), isFalse);
          final attempt = auth.signIn();
          final done = denied
              ? expectLater(attempt, throwsA(AuthProblem.denied))
              : attempt;
          final authorize = await opened.future;
          expect(authorize.queryParameters['provider'], 'github');
          expect(
            authorize.queryParameters['redirect_to'],
            'http://127.0.0.1:$port/auth/callback',
          );
          expect(store, isEmpty);
          final response = await http.get(
            native.redirect.replace(
              query: denied
                  ? 'error=access_denied&error_description=private'
                  : 'code=private',
              fragment: denied ? 'error=access_denied' : null,
            ),
          );
          expect(response.statusCode, 200);
          expect(
            response.body,
            contains('href="dev.looopmax.onagents://auth/callback"'),
          );
          expect(response.body, isNot(contains('private')));
          expect(response.headers['referrer-policy'], 'no-referrer');
          await done;
          if (denied) {
            expect(store, isEmpty);
            expect(calls, isEmpty);
            expect(auth.account, isNull);
          } else {
            expect(store.keys, ['session']);
            expect(auth.account?.id, 'one');
            expect(calls.single.url.queryParameters['grant_type'], 'pkce');
          }
          final available = await ServerSocket.bind(
            InternetAddress.loopbackIPv4,
            port,
          );
          await available.close();
        },
      );
    }
  });

  test(
    'desktop binds IPv4 loopback and ignores unrelated requests, saves privately',
    () async {
      final tmp = await Directory.systemTemp.createTemp('onagents-login-');
      addTearDown(() => tmp.delete(recursive: true));
      final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = socket.port;
      await socket.close();
      final opened = Completer<Uri>();
      final desktop = DesktopAuth(
        directory: tmp,
        port: port,
        launch: (url) async => opened.complete(url),
      );
      final auth = login(native: desktop);
      final signIn = auth.signIn();
      final url = await opened.future;
      expect(
        url.queryParameters['redirect_to'],
        'http://127.0.0.1:$port/auth/callback',
      );
      final callback = desktop.redirect.replace(query: 'code=secret-code');
      expect((await http.get(callback.replace(path: '/bad'))).statusCode, 404);
      expect((await http.post(callback)).statusCode, 404);
      expect(
        (await http.get(
          callback,
          headers: {'Host': 'untrusted.invalid'},
        )).statusCode,
        404,
      );
      final result = await http.get(callback);
      expect(result.statusCode, 200);
      expect(result.headers['cache-control'], 'no-store');
      expect(result.headers['referrer-policy'], 'no-referrer');
      expect(
        result.headers['content-security-policy'],
        contains("default-src 'none'"),
      );
      expect(result.body, contains('请返回 OnAgents 查看登录状态'));
      expect(result.body, isNot(contains('登录成功')));
      expect(result.body, isNot(contains('secret-code')));
      await signIn;
      final file = File('${tmp.path}/supabase-account.json');
      expect((await file.stat()).mode & 0x1ff, 0x180);
      expect((await desktop.read())!['user_id'], 'one');
      final reopened = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        port,
      );
      await reopened.close();
      await auth.signOut();
      expect(await file.exists(), isFalse);
    },
  );
}
