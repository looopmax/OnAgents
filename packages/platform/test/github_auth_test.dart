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
  int foregroundRequests = 0;
  @override
  Future<void> signInCompleted() async {
    foregroundRequests++;
  }

  bool failPendingCleanup = false;
  bool failRemoval = false;
  Future<void> Function()? beforeWrite;
  Future<void> Function()? beforeCancel;
  ({Json pending, Uri callback})? recovered;
  var opened = Completer<Uri>();
  var result = Completer<Uri>();

  @override
  Future<Uri> waitForReset() => result.future;

  @override
  Future<Uri> authorize(Uri url) async {
    opened.complete(url);
    return result.future;
  }

  @override
  Future<void> cancel() async {
    await beforeCancel?.call();
    if ((opened.isCompleted || pending?['resetEmail'] != null) &&
        !result.isCompleted) {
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

class _LateCallbackAuth extends MemoryAuth {
  @override
  Future<void> cancel() async {}
}

// The method-channel double needs a Flutter binding. Exercise real loopback
// sockets while all Supabase traffic remains on the injected MockClient.
class _LocalAuthBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

void main() {
  test(
    'missing configuration uses OnAgents, invalid overrides fail closed',
    () async {
      final dir = await Directory.systemTemp.createTemp('oa-auth-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/supabase.json');
      final builtIn = await AuthProject.load(configFile: file);
      expect(builtIn.origin.host, 'ayfuibribjgawvkhyxpj.supabase.co');
      expect(builtIn.key, startsWith('sb_publishable_'));
      await file.writeAsString('{"supabase_url":"https://test.invalid"}');
      await expectLater(
        AuthProject.load(configFile: file),
        throwsA(AuthProblem.unavailable),
      );
      await file.writeAsString(
        jsonEncode({
          'supabase_url': project.origin.origin,
          'anon_key': project.key,
        }),
      );
      final override = await AuthProject.load(configFile: file);
      expect(override.origin, project.origin);
      expect(override.key, project.key);
    },
  );

  _LocalAuthBinding();
  late MemoryAuth platform;
  late List<http.Request> calls;
  late Future<http.Response> Function(http.Request request) handler;

  GitHubLogin login({
    NativeAuth? native,
    Duration? timeout,
    Future<AuthProject> Function()? loadProject,
  }) {
    final auth = GitHubLogin(
      platform: native ?? platform,
      timeout: timeout ?? const Duration(minutes: 5),
      loadProject: loadProject ?? () async => project,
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

  void expectLocalRevocation(String access) {
    final logout = calls.where((r) => r.url.path == '/auth/v1/logout');
    expect(logout, hasLength(1));
    expect(logout.single.url.origin, project.origin.origin);
    expect(logout.single.url.queryParameters, {'scope': 'local'});
    expect(logout.single.headers['Authorization'], 'Bearer $access');
  }

  const email = 'oak@example.com';
  const password = ' test password! ';
  Json emailUser() => {
    ...user(provider: 'email'),
    'email': email,
    'email_confirmed_at': '2026-01-01T00:00:00Z',
  };
  Json emailGrant() => {...token(), 'user': emailUser()};
  http.Response ok(Json value) =>
      http.Response.bytes(utf8.encode(jsonEncode(value)), 200);

  test('password recovery uses PKCE without publishing the grant', () async {
    final auth = login();
    handler = (r) async => switch (r.url.path) {
      '/auth/v1/token' => ok(emailGrant()),
      '/auth/v1/user' => ok(emailUser()),
      _ => ok({}),
    };
    final sent = Completer<void>();
    final reset = auth.requestPasswordReset(email, sent.complete);
    await sent.future;
    final verifier = platform.pending!['verifier'] as String;
    final request = calls.single;
    expect(
      request.url,
      project.endpoint('recover', {
        'redirect_to': platform.redirect.toString(),
      }),
    );
    expect(jsonDecode(request.body), {
      'email': email,
      'code_challenge_method': 's256',
      'code_challenge': base64Url
          .encode(sha256.convert(ascii.encode(verifier)).bytes)
          .replaceAll('=', ''),
    });
    expect(auth.resetEmail, isNull);
    platform.result.complete(platform.redirect.replace(query: 'code=recovery'));
    await reset;
    expect(jsonDecode(calls.last.body), {
      'auth_code': 'recovery',
      'code_verifier': verifier,
    });
    expect(auth.resetEmail, email);
    expect(platform.pending, isNull);
    expect(auth.account, isNull);
    expect(platform.stored, isNull);
    await auth.resetPassword(password);
    final update = calls.singleWhere((r) => r.method == 'PUT');
    expect(update.url, project.endpoint('user'));
    expect(update.headers['Authorization'], 'Bearer access');
    expect(jsonDecode(update.body), {'password': password});
    expect(auth.resetEmail, isNull);
    await expectLater(
      auth.resetPassword(password),
      throwsA(AuthProblem.expired),
    );
    await Future<void>.delayed(Duration.zero);
    expectLocalRevocation('access');
  });

  test(
    'recovery after relaunch cannot log in or reset a different email',
    () async {
      final auth = login();
      handler = (r) async => ok(emailGrant());
      void pending(String address) {
        platform.recovered = (
          pending: {
            'origin': project.origin.origin,
            'created': unixTime,
            'resetEmail': address,
            'verifier': newVerifier(),
          },
          callback: platform.redirect.replace(query: 'code=recovery'),
        );
      }

      pending('other@example.org');
      await expectLater(auth.restore(), throwsA(AuthProblem.expired));
      expect(auth.resetEmail, isNull);
      pending(email);
      expect(await auth.restore(), isFalse);
      expect(auth.account, isNull);
      expect(platform.stored, isNull);
      expect(auth.resetEmail, email);
      await auth.cancelPasswordReset();
      expect(auth.resetEmail, isNull);
      expect(calls.where((r) => r.method == 'PUT'), isEmpty);
    },
  );

  test('expired recovery and cancellation allow a fresh request', () async {
    final auth = login();
    handler = (_) async => ok({});
    final sent = Completer<void>();
    final reset = auth.requestPasswordReset(email, sent.complete);
    await sent.future;
    final original = platform.pending!['verifier'];
    platform.result.complete(
      platform.redirect.replace(query: 'error_code=otp_expired'),
    );
    await expectLater(reset, throwsA(AuthProblem.expired));
    expect(platform.pending, isNull);
    platform.result = Completer<Uri>();
    final resent = Completer<void>();
    final retry = expectLater(
      auth.requestPasswordReset(email, resent.complete),
      throwsA(AuthProblem.cancelled),
    );
    await resent.future;
    expect(platform.pending!['verifier'], isNot(original));
    await auth.cancelPasswordReset();
    await retry;
    expect(platform.pending, isNull);
    expect(platform.stored, isNull);
  });

  test(
    'desktop recovery receives the link on the real loopback socket',
    () async {
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = probe.port;
      await probe.close();
      final desktop = DesktopAuth(
        port: port,
        launch: (_) async => fail('unexpected browser launch'),
      );
      final auth = login(native: desktop);
      handler = (_) async => ok(emailGrant());
      final sent = Completer<void>();
      final reset = auth.requestPasswordReset(email, sent.complete);
      await sent.future;
      final result = await http.get(
        desktop.redirect.replace(query: 'code=single-use'),
      );
      expect(result.body, contains('继续重置密码'));
      expect(result.body, isNot(contains('single-use')));
      await reset;
      expect(auth.resetEmail, email);
      await auth.cancelPasswordReset();
    },
  );

  test(
    'registration waits for confirmation without creating a session',
    () async {
      final auth = login();
      handler = (_) async => ok(user(provider: 'email'));
      expect(
        await auth.signInEmail(' $email ', password, register: true),
        isFalse,
      );
      expect(calls.single.url, project.endpoint('signup'));
      expect(calls.single.followRedirects, isFalse);
      expect(calls.single.headers['apikey'], project.key);
      expect(jsonDecode(calls.single.body), {
        'email': email,
        'password': password,
      });
      expect(platform.opened.isCompleted, isFalse);
      expect(platform.stored, isNull);
      expect(auth.account, isNull);
      handler = (_) async => ok(emailGrant());
      expect(await auth.signInEmail(email, password, register: true), isTrue);
      expect(auth.account!.isEmail, isTrue);
    },
  );

  test(
    'email password sign-in persists only session fields and restores and refreshes',
    () async {
      handler = (_) async => ok(emailGrant());
      final auth = login();
      expect(await auth.signInEmail(email, password, register: false), isTrue);
      expect(
        calls.single.url,
        project.endpoint('token', {'grant_type': 'password'}),
      );
      expect(jsonDecode(calls.single.body), {
        'email': email,
        'password': password,
      });
      expect(platform.stored!['provider'], 'email');
      expect(jsonEncode(platform.stored), isNot(contains(password)));
      expect(jsonEncode(platform.stored), isNot(contains(email)));
      expect(auth.account!.name, email);
      expect(auth.account!.login, isEmpty);
      expect(platform.pending, isNull);
      handler = (_) async => ok(emailUser());
      expect(await login().restore(), isTrue);
      expect(calls.last.url, project.endpoint('user'));
      platform.stored!['expires_at'] = unixTime - 1;
      handler = (_) async => ok({...emailGrant(), 'refresh_token': 'rotated'});
      final renewed = login();
      expect(await renewed.restore(), isTrue);
      expect(calls.last.url.queryParameters['grant_type'], 'refresh_token');
      expect(platform.stored!['refresh_token'], 'rotated');
      expect(platform.stored!['provider'], 'email');
      await renewed.signOut();
      expect(platform.stored, isNull);
      expectLocalRevocation('access');
    },
  );

  test(
    'email grant requires server confirmation and the original provider',
    () async {
      final auth = login();
      handler = (_) async => ok({...token(), 'user': user(provider: 'email')});
      await expectLater(
        auth.signInEmail(email, password, register: false),
        throwsA(AuthProblem.emailUnconfirmed),
      );
      expect(platform.stored, isNull);
      handler = (_) async => ok(token());
      await expectLater(
        auth.signInEmail(email, password, register: false),
        throwsA(AuthProblem.denied),
      );
      platform.stored = AuthSession.fromToken(
        emailGrant(),
        provider: LoginProvider.email,
      ).forDisk(project)..['expires_at'] = unixTime - 1;
      await expectLater(auth.restore(), throwsA(AuthProblem.denied));
      expect(auth.account, isNull);
    },
  );

  test(
    'email failures map to safe errors without exposing server responses',
    () async {
      final auth = login();
      for (final (register, code, status, problem) in [
        (false, 'invalid_credentials', 400, AuthProblem.invalidCredentials),
        (false, 'email_not_confirmed', 400, AuthProblem.emailUnconfirmed),
        (true, 'weak_password', 422, AuthProblem.registrationFailed),
        (true, 'over_email_send_rate_limit', 429, AuthProblem.rateLimited),
      ]) {
        handler = (_) async => http.Response(
          jsonEncode({'error_code': code, 'message': password}),
          status,
        );
        await expectLater(
          auth.signInEmail(email, password, register: register),
          throwsA(problem),
        );
        expect(platform.stored, isNull);
      }
    },
  );

  test(
    'device details use the current account and deletion requires a confirmed RPC',
    () async {
      final auth = login();
      platform.stored = AuthSession.fromToken(token()).forDisk(project);
      handler = (_) async =>
          http.Response.bytes(utf8.encode(jsonEncode(user())), 200);
      expect(await auth.restore(), isTrue);
      final api = auth.devices;
      final cert = 'a' * 64;
      handler = (request) async {
        expect(request.followRedirects, isFalse);
        expect(request.headers['Authorization'], 'Bearer access');
        expect(request.url.origin, project.origin.origin);
        if (request.method == 'PATCH') {
          expect(request.url.queryParameters['id'], 'eq.here');
          expect(
            jsonDecode(request.body)['client_info']['architecture'],
            'arm64',
          );
          return http.Response('', 204);
        }
        if (request.method == 'GET') {
          expect(request.url.queryParameters['cert_sha256'], 'eq.$cert');
          return http.Response(
            jsonEncode([
              {
                'id': 'there',
                'cert_sha256': cert,
                'user_id': 'one',
                'client_info': {
                  'hostname': 'mac.local',
                  'system': 'macOS 26',
                  'user': 'oak',
                  'architecture': 'arm64',
                },
                'endpoints': [
                  '127.0.0.1:47719',
                  '192.168.2.5:47719',
                  '[fd00::5]:47719',
                  'fd00::5',
                  '2001:db8::7',
                  '[::1]:123',
                  '[::]:123',
                  '[ff02::1]:12',
                  '192.168.1.1:70000',
                  'invalid',
                ],
              },
            ]),
            200,
          );
        }
        expect(request.url.path, '/rest/v1/rpc/remove_account_device');
        expect(jsonDecode(request.body), {
          'p_device_id': 'there',
          'p_host_id': cert,
          'p_current_device_id': 'here',
        });
        return http.Response('true', 200);
      };
      await api.publish('one', 'here', 'arm64');
      final facts = await api.inspect('one', 'there', cert);
      expect(facts.hostname, 'mac.local');
      expect(facts.addresses, ['192.168.2.5', 'fd00::5', '2001:db8::7']);
      expect(facts.user, 'oak');
      expect(facts.system, 'macOS 26');
      expect(await api.remove('one', 'here', 'here', cert), isFalse);
      await expectLater(
        api.remove('foreign', 'here', 'there', cert),
        throwsA(AuthProblem.denied),
      );
      expect(await api.remove('one', 'here', 'there', cert), isTrue);
      handler = (_) async => http.Response('false', 200);
      expect(await api.remove('one', 'here', 'there', cert), isFalse);
      handler = (_) async => http.Response('missing', 404);
      await expectLater(
        api.remove('one', 'here', 'there', cert),
        throwsA(AuthProblem.network),
      );
    },
  );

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
      expect(platform.foregroundRequests, 0);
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

  test(
    'retry uses an independent PKCE verifier and ignores the late callback',
    () async {
      final native = _LateCallbackAuth();
      final auth = login(native: native);
      final firstAttempt = expectLater(
        auth.signIn(),
        throwsA(AuthProblem.cancelled),
      );
      final firstUrl = await native.opened.future;
      final firstResult = native.result;
      final firstVerifier = native.pending!['verifier'] as String;
      await auth.cancel();
      await firstAttempt;
      expect(native.foregroundRequests, 0);
      expect(native.pending, isNull);

      native
        ..opened = Completer<Uri>()
        ..result = Completer<Uri>();
      final secondAttempt = auth.signIn();
      final secondUrl = await native.opened.future;
      final secondVerifier = native.pending!['verifier'] as String;
      expect(secondVerifier, isNot(firstVerifier));
      expect(
        secondUrl.queryParameters['code_challenge'],
        isNot(firstUrl.queryParameters['code_challenge']),
      );

      firstResult.complete(native.redirect.replace(query: 'code=late'));
      native.result.complete(native.redirect.replace(query: 'code=current'));
      await secondAttempt;
      expect(native.foregroundRequests, 1);
      final exchange = calls.single;
      final body = jsonDecode(exchange.body) as Json;
      expect(body['auth_code'], 'current');
      expect(body['code_verifier'], secondVerifier);
      final digest = sha256.convert(utf8.encode(secondVerifier));
      expect(
        base64UrlEncode(digest.bytes).replaceAll('=', ''),
        secondUrl.queryParameters['code_challenge'],
      );
      expect(native.stored?['user_id'], 'one');
    },
  );

  test('cleanup failure cannot leave a hidden signed-in account', () async {
    platform.failPendingCleanup = true;
    final auth = login();
    final signingIn = auth.signIn();
    await platform.opened.future;
    platform.result.complete(platform.redirect.replace(query: 'code=valid'));
    await expectLater(signingIn, throwsA(AuthProblem.storage));
    await Future<void>.delayed(Duration.zero);
    expectLocalRevocation('access');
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

  test(
    'cancel during the final write rolls back before the next login',
    () async {
      final auth = login();
      final writing = Completer<void>();
      final releaseWrite = Completer<void>();
      final releaseClose = Completer<void>();
      platform.beforeWrite = () async {
        writing.complete();
        await releaseWrite.future;
      };
      platform.result.complete(platform.redirect.replace(query: 'code=first'));
      final result = expectLater(auth.signIn(), throwsA(AuthProblem.cancelled));
      await writing.future;
      platform.beforeCancel = () => releaseClose.future;
      final cancel = auth.cancel();
      final repeat = auth.cancel();
      await expectLater(auth.signIn(), throwsA(AuthProblem.cancelled));
      await expectLater(auth.signIn(), throwsA(AuthProblem.cancelled));
      releaseWrite.complete();
      await Future<void>.delayed(Duration.zero);
      releaseClose.complete();
      await Future.wait([cancel, repeat, result]);
      expect(platform.foregroundRequests, 0);
      expectLocalRevocation('access');
      expect(platform.stored, isNull);
      expect(auth.account, isNull);
      expect(await auth.restore(), isFalse);
      platform
        ..beforeWrite = null
        ..beforeCancel = null
        ..opened = Completer<Uri>()
        ..result = Completer<Uri>();
      platform.result.complete(platform.redirect.replace(query: 'code=second'));
      await auth.signIn();
      expect(auth.account?.id, 'one');
    },
  );

  test(
    'failed rollback requests revocation and exposes a cleanup retry',
    () async {
      final auth = login();
      final writing = Completer<void>();
      final release = Completer<void>();
      platform.failRemoval = true;
      platform.beforeWrite = () async {
        writing.complete();
        await release.future;
      };
      platform.result.complete(platform.redirect.replace(query: 'code=first'));
      final result = expectLater(auth.signIn(), throwsA(AuthProblem.cleanup));
      await writing.future;
      final cancel = auth.cancel();
      release.complete();
      await Future.wait([cancel, result]);
      expect(auth.account, isNull);
      expectLocalRevocation('access');
      platform.failRemoval = false;
      await auth.signOut();
      expect(platform.stored, isNull);
    },
  );

  test('a late exchange revokes only the abandoned session', () async {
    final entered = Completer<void>();
    final response = Completer<http.Response>();
    handler = (_) {
      entered.complete();
      return response.future;
    };
    var current = project;
    final auth = login(loadProject: () async => current);
    final result = expectLater(auth.signIn(), throwsA(AuthProblem.cancelled));
    await platform.opened.future;
    platform.result.complete(platform.redirect.replace(query: 'code=test'));
    await entered.future;
    await auth.cancel();
    // A slow token endpoint must not hold the login page until timeout.
    await result.timeout(const Duration(seconds: 1));
    current = AuthProject('https://second.invalid', 'sb_publishable_second');
    platform
      ..opened = Completer<Uri>()
      ..result = Completer<Uri>();
    platform.result.complete(platform.redirect.replace(query: 'code=second'));
    handler = (request) async {
      if (request.url.path == '/auth/v1/logout') return http.Response('', 204);
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({...token(id: 'second'), 'access_token': 'new'}),
        ),
        200,
      );
    };
    await auth.signIn();
    response.complete(
      http.Response.bytes(utf8.encode(jsonEncode(token())), 200),
    );
    await Future<void>.delayed(Duration.zero);
    expectLocalRevocation('access');
    expect(platform.stored?['supabase_url'], current.origin.origin);
    expect(platform.stored?['access_token'], 'new');
    expect(platform.stored?['user_id'], 'second');
    expect(auth.account?.id, 'second');
  });

  test(
    'a failed session write revokes the unused grant without waiting for the network',
    () async {
      final stopped = Completer<http.Response>();
      handler = (request) async {
        if (request.url.path == '/auth/v1/logout') return stopped.future;
        return http.Response.bytes(utf8.encode(jsonEncode(token())), 200);
      };
      final auth = login();
      platform.beforeWrite = () async => throw AuthProblem.storage;
      platform.result.complete(platform.redirect.replace(query: 'code=valid'));
      try {
        await expectLater(
          auth.signIn().timeout(const Duration(seconds: 1)),
          throwsA(AuthProblem.storage),
        );
        await Future<void>.delayed(Duration.zero);
        expectLocalRevocation('access');
        expect(platform.foregroundRequests, 0);
        expect(auth.account, isNull);
        expect(platform.stored, isNull);
      } finally {
        stopped.complete(http.Response('{}', 503));
      }
    },
  );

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

  test('a recovered authorization is revoked if it cannot be saved', () async {
    platform.recovered = (
      pending: {
        'verifier': newVerifier(),
        'origin': project.origin.origin,
        'created': unixTime,
      },
      callback: platform.redirect.replace(query: 'code=return'),
    );
    platform.beforeWrite = () async => throw const FileSystemException();
    final auth = login();
    await expectLater(auth.restore(), throwsA(AuthProblem.storage));
    await Future<void>.delayed(Duration.zero);
    expectLocalRevocation('access');
    expect(auth.account, isNull);
    expect(platform.stored, isNull);
  });

  test('a rejected exchange does not request logout', () async {
    final auth = login();
    handler = (_) async => http.Response('{}', 400);
    platform.result.complete(platform.redirect.replace(query: 'code=bad'));
    await expectLater(auth.signIn(), throwsA(AuthProblem.invalid));
    await Future<void>.delayed(Duration.zero);
    expect(calls.single.url.path, '/auth/v1/token');
    expect(auth.account, isNull);
    expect(platform.stored, isNull);
  });

  test(
    'an unavailable token exchange cannot create an offline account',
    () async {
      final auth = login();
      handler = (_) async => http.Response('{}', 503);
      platform.result.complete(
        platform.redirect.replace(query: 'code=offline'),
      );
      await expectLater(auth.signIn(), throwsA(AuthProblem.network));
      expect(auth.account, isNull);
      expect(platform.stored, isNull);
      expect(platform.pending, isNull);
      expect(await auth.restore(), isFalse);
      expect(calls, hasLength(1));
    },
  );

  test(
    'a cold restore needs verification but a valid open session survives an outage',
    () async {
      final auth = login();
      final stored = AuthSession.fromToken(token()).forDisk(project);
      platform.stored = stored;
      handler = (_) async => throw const SocketException('offline');
      await expectLater(auth.restore(), throwsA(AuthProblem.network));
      expect(auth.account, isNull);
      expect(platform.stored, stored);

      handler = (_) async =>
          http.Response.bytes(utf8.encode(jsonEncode(user())), 200);
      expect(await auth.restore(), isTrue);
      expect(auth.account!.id, 'one');
      final checked = Completer<void>();
      handler = (_) async {
        checked.complete();
        return http.Response('{}', 503);
      };
      auth.resume();
      await checked.future;
      await Future<void>.delayed(Duration.zero);
      expect(auth.account!.id, 'one');
      expect(platform.stored, stored);
      final expired = auth.invalidations.first;
      handler = (_) async => http.Response('{}', 403);
      auth.resume();
      expect(await expired, AuthProblem.expired);
      expect(auth.account, isNull);
      expect(calls.map((c) => c.url.path), everyElement('/auth/v1/user'));
    },
  );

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

  test('two devices share an account but not a session or logout', () async {
    final second = MemoryAuth();
    final devices = [platform, second];
    final accounts = [login(), login(native: second)];
    final active = <String>{};
    handler = (request) async {
      if (request.url.path == '/auth/v1/token') {
        final body = jsonDecode(request.body) as Json;
        final device = body['auth_code'];
        final id = 'device-$device';
        active.add('Bearer $id');
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              ...token(),
              'access_token': id,
              'refresh_token': 'refresh-$id',
            }),
          ),
          200,
        );
      }
      final bearer = request.headers['Authorization'];
      if (!active.contains(bearer)) return http.Response('{}', 401);
      if (request.url.path == '/auth/v1/user') {
        return http.Response.bytes(utf8.encode(jsonEncode(user())), 200);
      }
      if (request.url.path == '/auth/v1/logout' &&
          request.url.queryParameters['scope'] == 'local') {
        active.remove(bearer);
        return http.Response('', 204);
      }
      return http.Response('{}', 400);
    };
    for (var i = 0; i < devices.length; i++) {
      final device = devices[i];
      device.result.complete(device.redirect.replace(query: 'code=$i'));
      await accounts[i].signIn();
    }
    expect(accounts.first.account?.id, 'one');
    expect(accounts.last.account?.id, 'one');
    expect(
      platform.stored!['refresh_token'],
      isNot(second.stored!['refresh_token']),
    );
    await accounts.first.signOut();
    expect(active, {'Bearer device-1'});
    expect(await login().restore(), isFalse);
    final restored = login(native: second);
    expect(await restored.restore(), isTrue);
    expect(restored.account?.id, 'one');
    expect(calls.last.headers['Authorization'], 'Bearer device-1');
  });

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

  group('Native browser return', () {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late Map<String, String> store;
    late Completer<Uri> opened;
    late String? callback;
    late int closed;
    late int activations;
    Completer<String>? applePending;
    String? appleNonce;
    Future<void> Function()? onActivate;

    setUp(() {
      store = {};
      opened = Completer<Uri>();
      callback = null;
      closed = 0;
      applePending = null;
      activations = 0;
      onActivate = null;
      messenger.setMockMethodCallHandler(ChannelAuth.channel, (call) async {
        switch (call.method) {
          case 'cancelApple':
            closed++;
          case 'signInApple':
            appleNonce = call.arguments as String;
            return applePending?.future ?? 'native.identity.token';
          case 'open':
            opened.complete(Uri.parse(call.arguments as String));
          case 'activate':
            expect(call.arguments, isNull);
            activations++;
            await onActivate?.call();
          case 'closeBrowser':
            closed++;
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
      messenger.setMockMethodCallHandler(ChannelAuth.channel, null);
    });

    test(
      'macOS uses native Apple authorization and cancels without opening a browser',
      () async {
        final native = DesktopAuth.macos();
        final auth = login(native: native);
        expect(auth.supportsApple, isTrue);
        expect(login(native: DesktopAuth()).supportsApple, isFalse);
        handler = (_) async => ok(token(provider: 'github'));
        await expectLater(auth.signInApple(), throwsA(AuthProblem.denied));
        expect(appleNonce, hasLength(64));
        expect(opened.isCompleted, isFalse);
        expect(closed, 1);
        expect(jsonDecode(calls.first.body)['provider'], 'apple');
        expect(auth.account, isNull);
      },
    );

    test('macOS signing failure is distinct from Apple cancellation', () async {
      messenger.setMockMethodCallHandler(ChannelAuth.channel, (call) async {
        if (call.method == 'signInApple') {
          throw PlatformException(code: 'missing_entitlement');
        }
        return null;
      });
      final auth = login(native: DesktopAuth.macos());
      await expectLater(auth.signInApple(), throwsA(AuthProblem.appleSigning));
      expect(calls, isEmpty);
    });

    test('Apple timeout closes the sheet and permits retry', () async {
      final auth = login(
        native: ChannelAuth.ios(),
        timeout: const Duration(milliseconds: 50),
      );
      applePending = Completer<String>();
      await expectLater(auth.signInApple(), throwsA(AuthProblem.timeout));
      expect(closed, 1);
      applePending!.complete('late.token');
      applePending = null;
      handler = (_) async => ok(token(provider: 'apple'));
      await auth.signInApple();
      expect(calls, hasLength(1));
      expect(auth.account!.isApple, isTrue);
    });

    test(
      'linked Apple, GitHub and password sessions retain the same UID',
      () async {
        final native = ChannelAuth.ios();
        final auth = login(native: native);
        final linked = {
          ...emailUser(),
          'app_metadata': {
            'provider': 'github',
            'providers': ['github', 'apple', 'email'],
          },
          'identities': [
            for (final p in ['github', 'apple', 'email']) {'provider': p},
          ],
        };
        handler = (request) async {
          if (request.method == 'PUT') {
            expect(request.url, project.endpoint('user'));
            expect(request.followRedirects, isFalse);
            expect(request.headers['Authorization'], 'Bearer access');
            expect(jsonDecode(request.body), {'password': password});
            return ok(linked);
          }
          if (request.url.path.endsWith('/logout')) {
            return http.Response('', 204);
          }
          if (request.url.queryParameters['grant_type'] == 'id_token') {
            return ok({
              ...token(),
              'user': {
                ...emailUser(),
                'app_metadata': {
                  'provider': 'github',
                  'providers': ['github', 'apple'],
                },
                'identities': [
                  {'provider': 'github'},
                  {'provider': 'apple'},
                ],
              },
            });
          }
          return ok({...token(), 'user': linked});
        };
        await auth.signInApple();
        expect(auth.passwordEmail, email);
        final uid = auth.account!.id;
        await auth.setEmailPassword(password);
        expect(store.toString(), isNot(contains(password)));
        await auth.signOut();
        expect(
          await auth.signInEmail(email, password, register: false),
          isTrue,
        );
        expect(auth.account!.id, uid);
        expect((await native.read())!['user_id'], uid);
        expect(GitHubAccount.fromUser(linked, LoginProvider.github).id, uid);
        handler = (_) async => ok({...linked, 'id': 'another'});
        await expectLater(
          auth.setEmailPassword(password),
          throwsA(AuthProblem.denied),
        );
        expect(auth.account!.id, uid);
        handler = (_) async =>
            http.Response('{"error_code":"reauthentication_needed"}', 422);
        await expectLater(
          auth.setEmailPassword(password),
          throwsA(AuthProblem.expired),
        );
      },
    );

    test('an unverified Apple address cannot set a password', () async {
      final auth = login(native: ChannelAuth.ios());
      handler = (_) async => ok({
        ...token(),
        'user': {...user(provider: 'apple'), 'email': email},
      });
      await auth.signInApple();
      expect(auth.passwordEmail, isNull);
      await expectLater(
        auth.setEmailPassword(password),
        throwsA(AuthProblem.emailUnconfirmed),
      );
      expect(calls, hasLength(1));
    });

    test(
      'iOS Apple uses a one-time nonce and verifies identity on refresh',
      () async {
        final native = ChannelAuth.ios();
        final auth = login(native: native);
        expect(auth.supportsApple, isTrue);
        expect(login().supportsApple, isFalse);
        handler = (_) async => ok(token(provider: 'apple'));
        await auth.signInApple();
        expect(appleNonce, matches(RegExp(r'^[A-Za-z0-9_-]{64}$')));
        expect(
          calls.single.url,
          project.endpoint('token', {'grant_type': 'id_token'}),
        );
        expect(jsonDecode(calls.single.body), {
          'provider': 'apple',
          'id_token': 'native.identity.token',
          'nonce': appleNonce,
        });
        expect(opened.isCompleted, isFalse);
        expect(auth.account!.isApple, isTrue);
        expect(store.values.single, isNot(contains(appleNonce!)));
        expect(store.values.single, isNot(contains('native.identity.token')));
        final stored = (await native.read())!;
        expect(stored['provider'], 'apple');
        platform.stored = {...stored, 'expires_at': unixTime - 1};
        final restored = login();
        expect(await restored.restore(), isTrue);
        expect(restored.account!.isApple, isTrue);
        platform.stored = {...stored, 'expires_at': unixTime - 1};
        handler = (_) async => ok(token());
        await expectLater(login().restore(), throwsA(AuthProblem.denied));
        final old = appleNonce;
        await auth.signOut();
        await expectLater(auth.signInApple(), throwsA(AuthProblem.denied));
        expect(appleNonce, isNot(old));
        expect(store, isEmpty);
      },
    );

    test(
      'disposing an old iOS login keeps the current Safari handler',
      () async {
        final old = ChannelAuth.ios();
        final current = ChannelAuth.ios();
        addTearDown(current.dispose);
        old.dispose();
        final pending = current.authorize(
          Uri.https('example.invalid', '/authorize'),
        );
        final cancelled = expectLater(
          pending.timeout(const Duration(seconds: 3)),
          throwsA(AuthProblem.cancelled),
        );
        await opened.future;
        await messenger.handlePlatformMessage(
          ChannelAuth.channel.name,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('browserClosed'),
          ),
          (_) {},
        );
        await cancelled;
        expect(store, isEmpty);
      },
    );

    for (final cancel in [false, true]) {
      test(
        'iOS Safari persists PKCE until app callback or cancellation, cancel=$cancel',
        () async {
          final native = ChannelAuth.ios();
          final auth = login(native: native);
          expect(await auth.restore(), isFalse);
          final attempt = auth.signIn();
          final done = cancel
              ? expectLater(attempt, throwsA(AuthProblem.cancelled))
              : attempt;
          final launch = await opened.future;
          expect(
            launch.queryParameters['redirect_to'],
            'dev.looopmax.onagents://auth/callback',
          );
          expect(store.keys, ['pending']);
          final pending = jsonDecode(store['pending']!) as Json;
          expect(pending['origin'], project.origin.origin);
          expect(launch.toString(), isNot(contains(pending['verifier'])));
          if (!cancel) callback = '${native.redirect}?code=approved';
          await messenger.handlePlatformMessage(
            ChannelAuth.channel.name,
            const StandardMethodCodec().encodeMethodCall(
              MethodCall(cancel ? 'browserClosed' : 'callbackReady'),
            ),
            (_) {},
          );
          await done.timeout(const Duration(seconds: 3));
          expect(closed, 1);
          expect(store.keys, cancel ? isEmpty : ['session']);
          expect(auth.account != null, !cancel);
          expect(callback, isNull);
          if (cancel) {
            expect(calls, isEmpty);
          } else {
            expect(jsonDecode(calls.single.body), {
              'auth_code': 'approved',
              'code_verifier': pending['verifier'],
            });
          }
        },
      );
    }

    test('iOS cold launch consumes a pending callback exactly once', () async {
      final old = ChannelAuth.ios();
      final verifier = newVerifier();
      await old.remember({
        'verifier': verifier,
        'origin': project.origin.origin,
        'created': unixTime,
      });
      old.dispose();
      final current = ChannelAuth.ios();
      final auth = login(native: current);
      expect(await auth.restore(), isFalse);
      expect(store.containsKey('pending'), isTrue);
      final ready = Completer<void>();
      current.onRecoveryReady = ready.complete;
      callback = '${old.redirect}?code=returned';
      await messenger.handlePlatformMessage(
        ChannelAuth.channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('callbackReady'),
        ),
        (_) {},
      );
      await ready.future.timeout(const Duration(seconds: 3));
      expect(await auth.restore(), isTrue);
      expect(auth.account?.id, 'one');
      expect(jsonDecode(calls.single.body), {
        'auth_code': 'returned',
        'code_verifier': verifier,
      });
      expect(store.keys, ['session']);
      expect(callback, isNull);
      expect(await current.recover(), isNull);
      expect(calls, hasLength(1));
    });

    test(
      'macOS activates once after persistence, even if focus is unavailable',
      () async {
        final tmp = await Directory.systemTemp.createTemp('onagents-mac-');
        addTearDown(() => tmp.delete(recursive: true));
        final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final port = socket.port;
        await socket.close();
        final native = DesktopAuth.macos(directory: tmp, port: port);
        expect(native.hostRefreshes, isTrue);
        final auth = login(native: native);
        final committed = Completer<String>();
        onActivate = () async {
          committed.complete((await native.read())!['user_id'] as String);
          throw PlatformException(code: 'window-unavailable');
        };
        final attempt = auth.signIn();
        final launch = await opened.future;
        expect(launch.queryParameters['provider'], 'github');
        expect(launch.queryParameters['code_challenge_method'], 's256');
        expect(
          launch.queryParameters['redirect_to'],
          native.redirect.toString(),
        );
        final response = await http.get(
          native.redirect.replace(query: 'code=approved'),
        );
        expect(response.statusCode, 200);
        await attempt;
        expect(activations, 1);
        expect(await committed.future, 'one');
        expect(auth.account, isNotNull);
        expect((await native.read())!['user_id'], 'one');
        handler = (request) async =>
            http.Response.bytes(utf8.encode(jsonEncode(user())), 200);
        final restored = login(native: native);
        expect(await restored.restore(), isTrue);
        expect(activations, 1);
        expect(store, isEmpty);
        expect(closed, 0);
        await auth.signOut();
        expect(await native.read(), isNull);
      },
    );

    for (final platform in ['Windows', 'HarmonyOS']) {
      test(
        '$platform delegates credential persistence but keeps the verifier in memory',
        () async {
          final socket = await ServerSocket.bind(
            InternetAddress.loopbackIPv4,
            0,
          );
          final port = socket.port;
          await socket.close();
          final native = platform == 'Windows'
              ? ChannelAuth.windows(port: port)
              : ChannelAuth.ohos(port: port);
          final auth = login(native: native);
          expect(native.hostRefreshes, isFalse);
          expect(await auth.restore(), isFalse);
          final attempt = auth.signIn();
          final launch = await opened.future;
          expect(launch.queryParameters['provider'], 'github');
          expect(
            launch.toString(),
            contains(
              'redirect_to=http%3A%2F%2F127.0.0.1%3A$port%2Fauth%2Fcallback',
            ),
          );
          expect(store, isEmpty);
          final response = await http.get(
            native.redirect.replace(query: 'code=approved'),
          );
          expect(response.statusCode, 200);
          expect(response.body, isNot(contains('href=')));
          await attempt;
          expect(closed, 0);
          expect(store.keys, ['session']);
          await auth.signOut();
          expect(store, isEmpty);
        },
      );
    }

    test('Android defaults to the registered native GitHub return', () {
      final native = ChannelAuth.android();
      addTearDown(native.dispose);
      expect(
        native.redirect.toString(),
        'dev.looopmax.onagents://auth/callback',
      );
    });

    test(
      'app links recover only with the matching encrypted pending login',
      () async {
        final native = ChannelAuth.android();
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
          final native = ChannelAuth.android(loopback: true, port: port);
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
      var opened = Completer<Uri>();
      final desktop = DesktopAuth(
        directory: tmp,
        port: port,
        launch: (url) async => opened.complete(url),
      );
      final auth = login(native: desktop);
      final first = expectLater(auth.signIn(), throwsA(AuthProblem.cancelled));
      final previous = await opened.future;
      await auth.cancel();
      await first;
      expect(calls, isEmpty);
      expect(await desktop.read(), isNull);

      opened = Completer<Uri>();
      final signIn = auth.signIn();
      final url = await opened.future;
      expect(
        url.queryParameters['code_challenge'],
        isNot(previous.queryParameters['code_challenge']),
      );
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
      final exchange = jsonDecode(calls.single.body) as Json;
      expect(exchange['auth_code'], 'secret-code');
      final verifier = exchange['code_verifier'] as String;
      expect(
        base64UrlEncode(
          sha256.convert(ascii.encode(verifier)).bytes,
        ).replaceAll('=', ''),
        url.queryParameters['code_challenge'],
      );
      final file = File('${tmp.path}/supabase-account.json');
      expect((await file.stat()).mode & 0x1ff, 0x180);
      expect((await desktop.read())!['user_id'], 'one');
      final saved = await file.readAsString();
      expect(saved, isNot(contains('secret-code')));
      expect(saved, isNot(contains(verifier)));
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
