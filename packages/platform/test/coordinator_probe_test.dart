import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:onagents_platform/src/auth/coordinator_probe.dart';
import 'package:onagents_platform/src/auth/github_auth.dart';
import 'package:onagents_platform/src/auth/native_auth.dart';
import 'package:onagents_platform/src/auth/supabase.dart';

final project = AuthProject(
  'https://example.supabase.co',
  'sb_publishable_testkey',
);

class _FakeNativeAuth extends NativeAuth {
  _FakeNativeAuth({this.stored, this.readError});

  Json? stored;
  Object? readError;

  @override
  Uri get redirect => Uri.parse('dev.looopmax.onagents://auth/callback');

  @override
  bool get hostRefreshes => false;

  @override
  Future<Json?> read() async {
    final error = readError;
    if (error != null) throw error;
    return stored;
  }

  @override
  Future<void> save(Json? value) async {
    stored = value;
  }

  @override
  Future<Uri> authorize(Uri url) async => url;

  @override
  Future<void> cancel() async {}
}

class _TrackingClient extends http.BaseClient {
  _TrackingClient(this.inner);

  final http.Client inner;
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      inner.send(request);

  @override
  void close() {
    closed = true;
    inner.close();
  }
}

Json _diskSession({
  String id = 'owner-1',
  String access = 'fresh-access-token',
  int? expires,
  AuthProject? forProject,
}) {
  return AuthSession(
    id,
    access,
    'refresh-token-value',
    expires ?? (unixTime + 3600),
  ).forDisk(forProject ?? project);
}

http.Response _jsonResponse(Object body, int status) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

void main() {
  test(
    'health 200 + token + whoami 200 verifies auth and clock skew',
    () async {
      const token = 'secret-access-token-value';
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET') {
          return _jsonResponse({
            'ok': true,
            'service': 'onagents-coordinator',
            'build': 'test-build',
          }, 200);
        }
        return _jsonResponse({
          'ok': true,
          'public_ip': '203.0.113.10',
          'server_time': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        }, 200);
      });
      final probe = CoordinatorProbe(
        loadContext: () async => (project: project, token: token),
        client: client,
      );
      addTearDown(probe.close);

      final before = DateTime.now();
      final result = (await probe.check())!;
      expect(result.reachable, isTrue);
      expect(result.health, CoordinatorHealthStatus.reachable);
      expect(result.healthHttpStatus, 200);
      expect(result.healthRttMs, isNotNull);
      expect(result.auth, CoordinatorAuthStatus.verified);
      expect(result.authHttpStatus, 200);
      expect(result.authRttMs, isNotNull);
      expect(result.clockSkewSeconds, isNotNull);
      expect(result.clockSkewSeconds!.abs(), lessThanOrEqualTo(5));
      expect(result.checkedAt.difference(before).inSeconds.abs(), lessThan(5));

      expect(requests, hasLength(2));
      final healthReq = requests[0];
      expect(healthReq.method, 'GET');
      expect(healthReq.url.path, '/functions/v1/coordinator/health');
      expect(healthReq.url.origin, 'https://example.supabase.co');
      expect(healthReq.headers['apikey'], project.key);
      expect(healthReq.headers['Authorization'], isNull);
      expect(healthReq.headers['authorization'], isNull);
      expect(healthReq.followRedirects, isFalse);

      final authReq = requests[1];
      expect(authReq.method, 'POST');
      expect(authReq.url.path, '/functions/v1/coordinator');
      expect(authReq.headers['Authorization'], 'Bearer $token');
      expect(authReq.headers['apikey'], project.key);
      expect(authReq.headers['content-type'], contains('application/json'));
      expect(jsonDecode(authReq.body), {'action': 'net.whoami'});
      expect(authReq.followRedirects, isFalse);
    },
  );

  test(
    'whoami 401 maps to unauthorized and never leaks message or token',
    () async {
      const token = 'super-secret-access-token';
      final client = MockClient((request) async {
        if (request.method == 'GET') {
          return _jsonResponse({'ok': true}, 200);
        }
        return _jsonResponse({
          'ok': false,
          'code': 'INVALID_TOKEN',
          'message': 'secret detail for $token',
        }, 401);
      });
      final probe = CoordinatorProbe(
        loadContext: () async => (project: project, token: token),
        client: client,
      );
      addTearDown(probe.close);

      final result = (await probe.check())!;
      expect(result.reachable, isTrue);
      expect(result.httpResponded, isTrue);
      expect(result.auth, CoordinatorAuthStatus.unauthorized);
      expect(result.authHttpStatus, 401);
      expect(result.authCode, 'INVALID_TOKEN');

      final rendered = [
        result.toString(),
        result.authCode,
        result.health.toString(),
        result.auth.toString(),
      ].join(' ');
      expect(rendered, isNot(contains('secret detail')));
      expect(rendered, isNot(contains(token)));
    },
  );

  test(
    'whoami 403 SESSION_RETIRED maps to forbidden with reachable health',
    () async {
      final client = MockClient((request) async {
        if (request.method == 'GET') return _jsonResponse({'ok': true}, 200);
        return _jsonResponse({
          'ok': false,
          'code': 'SESSION_RETIRED',
          'message': 'internal detail',
        }, 403);
      });
      final probe = CoordinatorProbe(
        loadContext: () async => (project: project, token: 'tok'),
        client: client,
      );
      addTearDown(probe.close);

      final result = (await probe.check())!;
      expect(result.reachable, isTrue);
      expect(result.auth, CoordinatorAuthStatus.forbidden);
      expect(result.authHttpStatus, 403);
      expect(result.authCode, 'SESSION_RETIRED');
    },
  );

  test('whoami 503 AUTH_UNAVAILABLE maps to dependencyUnavailable', () async {
    final client = MockClient((request) async {
      if (request.method == 'GET') return _jsonResponse({'ok': true}, 200);
      return _jsonResponse({'ok': false, 'code': 'AUTH_UNAVAILABLE'}, 503);
    });
    final probe = CoordinatorProbe(
      loadContext: () async => (project: project, token: 'tok'),
      client: client,
    );
    addTearDown(probe.close);

    final result = (await probe.check())!;
    expect(result.reachable, isTrue);
    expect(result.httpResponded, isTrue);
    expect(result.auth, CoordinatorAuthStatus.dependencyUnavailable);
    expect(result.authHttpStatus, 503);
    expect(result.authCode, 'AUTH_UNAVAILABLE');
  });

  test('authCode rejects lowercase, whitespace, and oversized codes', () async {
    for (final badCode in [
      'auth bad',
      'auth_unavailable',
      'AUTH_UNAVAILABLE\nextra',
      'A' * 49,
      '',
    ]) {
      final client = MockClient((request) async {
        if (request.method == 'GET') return _jsonResponse({'ok': true}, 200);
        return _jsonResponse({'ok': false, 'code': badCode}, 503);
      });
      final probe = CoordinatorProbe(
        loadContext: () async => (project: project, token: 'tok'),
        client: client,
      );
      final result = (await probe.check())!;
      expect(result.auth, CoordinatorAuthStatus.dependencyUnavailable);
      expect(result.authCode, '', reason: 'code=$badCode');
      probe.close();
    }
  });

  test('health 200 with null or empty token skips net.whoami', () async {
    for (final token in <String?>[null, '']) {
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        return _jsonResponse({'ok': true}, 200);
      });
      final probe = CoordinatorProbe(
        loadContext: () async => (project: project, token: token),
        client: client,
      );
      final result = (await probe.check())!;
      expect(result.reachable, isTrue);
      expect(result.auth, CoordinatorAuthStatus.notChecked);
      expect(result.authHttpStatus, isNull);
      expect(result.authRttMs, isNull);
      expect(requests, hasLength(1));
      probe.close();
    }
  });

  group('CoordinatorProbe.fromLogin', () {
    GitHubLogin makeLogin(_FakeNativeAuth platform) {
      final login = GitHubLogin(
        platform: platform,
        loadProject: () async => project,
        client: MockClient((_) async => http.Response('', 500)),
      );
      addTearDown(login.dispose);
      return login;
    }

    test('reads matching fresh session token from platform.read()', () async {
      final auth = _FakeNativeAuth(
        stored: _diskSession(id: 'owner-1', access: 'fresh-access-123'),
      );
      final probe = CoordinatorProbe.fromLogin(makeLogin(auth), 'owner-1');
      addTearDown(probe.close);

      final context = await probe.loadContext();
      expect(context.project, project);
      expect(context.token, 'fresh-access-123');
    });

    test('ignores expired, expiring-now, and wrong-owner sessions', () async {
      final cases = <Json?>[
        _diskSession(expires: unixTime - 60),
        _diskSession(expires: unixTime),
        _diskSession(id: 'owner-2'),
        null,
      ];
      for (final stored in cases) {
        final auth = _FakeNativeAuth(stored: stored);
        final probe = CoordinatorProbe.fromLogin(makeLogin(auth), 'owner-1');
        final context = await probe.loadContext();
        expect(context.token, isNull, reason: 'stored=$stored');
        expect(context.project, project);
        probe.close();
      }
    });

    test(
      'returns null token when platform.read throws or session invalid',
      () async {
        final throwing = _FakeNativeAuth(
          readError: StateError('keychain locked'),
        );
        final probe1 = CoordinatorProbe.fromLogin(
          makeLogin(throwing),
          'owner-1',
        );
        final ctx1 = await probe1.loadContext();
        expect(ctx1.token, isNull);
        expect(ctx1.project, project);
        probe1.close();

        final wrongProject = AuthProject(
          'https://other.supabase.co',
          'sb_publishable_otherkey',
        );
        final mismatched = _FakeNativeAuth(
          stored: _diskSession(forProject: wrongProject),
        );
        final probe2 = CoordinatorProbe.fromLogin(
          makeLogin(mismatched),
          'owner-1',
        );
        final ctx2 = await probe2.loadContext();
        expect(ctx2.token, isNull);
        probe2.close();
      },
    );
  });

  test(
    'health timeout maps to timeout without HTTP status and skips POST',
    () async {
      final methods = <String>[];
      final never = Completer<http.Response>();
      final client = MockClient((request) {
        methods.add(request.method);
        return never.future;
      });
      final probe = CoordinatorProbe(
        loadContext: () async => (project: project, token: 'tok'),
        client: client,
        healthTimeout: const Duration(milliseconds: 30),
      );
      addTearDown(probe.close);

      final sw = Stopwatch()..start();
      final result = (await probe.check())!;
      sw.stop();

      expect(sw.elapsedMilliseconds, lessThan(500));
      expect(result.health, CoordinatorHealthStatus.timeout);
      expect(result.reachable, isFalse);
      expect(result.httpResponded, isFalse);
      expect(result.healthHttpStatus, isNull);
      expect(result.auth, CoordinatorAuthStatus.notChecked);
      expect(methods, ['GET']);
    },
  );

  test(
    'health 503 HTTP response maps to httpError with httpResponded true',
    () async {
      final methods = <String>[];
      final client = MockClient((request) async {
        methods.add(request.method);
        return _jsonResponse({'ok': false}, 503);
      });
      final probe = CoordinatorProbe(
        loadContext: () async => (project: project, token: 'tok'),
        client: client,
      );
      addTearDown(probe.close);

      final result = (await probe.check())!;
      expect(result.health, CoordinatorHealthStatus.httpError);
      expect(result.httpResponded, isTrue);
      expect(result.healthHttpStatus, 503);
      expect(result.reachable, isFalse);
      expect(result.auth, CoordinatorAuthStatus.notChecked);
      expect(methods, ['GET']);
    },
  );

  test('health 200 with non-JSON or ok!=true body maps to httpError', () async {
    for (final response in [
      http.Response('not json', 200),
      _jsonResponse({'ok': false}, 200),
      _jsonResponse([1, 2, 3], 200),
    ]) {
      final client = MockClient((_) async => response);
      final probe = CoordinatorProbe(
        loadContext: () async => (project: project, token: 'tok'),
        client: client,
      );
      final result = (await probe.check())!;
      expect(result.health, CoordinatorHealthStatus.httpError);
      expect(result.httpResponded, isTrue);
      expect(result.reachable, isFalse);
      expect(result.auth, CoordinatorAuthStatus.notChecked);
      probe.close();
    }
  });

  test(
    'health ClientException maps to unreachable without HTTP status',
    () async {
      final methods = <String>[];
      final client = MockClient((request) async {
        methods.add(request.method);
        throw http.ClientException('down');
      });
      final probe = CoordinatorProbe(
        loadContext: () async => (project: project, token: 'tok'),
        client: client,
      );
      addTearDown(probe.close);

      final result = (await probe.check())!;
      expect(result.health, CoordinatorHealthStatus.unreachable);
      expect(result.httpResponded, isFalse);
      expect(result.healthHttpStatus, isNull);
      expect(result.reachable, isFalse);
      expect(result.auth, CoordinatorAuthStatus.notChecked);
      expect(methods, ['GET']);
    },
  );

  test(
    'loadContext failure maps to unreachable without HTTP requests',
    () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        return _jsonResponse({'ok': true}, 200);
      });
      final probe = CoordinatorProbe(
        loadContext: () async => throw StateError('no config'),
        client: client,
      );
      addTearDown(probe.close);

      final result = (await probe.check())!;
      expect(result.health, CoordinatorHealthStatus.unreachable);
      expect(result.reachable, isFalse);
      expect(result.httpResponded, isFalse);
      expect(result.auth, CoordinatorAuthStatus.notChecked);
      expect(calls, 0);
    },
  );

  test('isCancelled true after health returns null and skips POST', () async {
    final methods = <String>[];
    final client = MockClient((request) async {
      methods.add(request.method);
      return _jsonResponse({'ok': true}, 200);
    });
    final probe = CoordinatorProbe(
      loadContext: () async => (project: project, token: 'tok'),
      client: client,
    );
    addTearDown(probe.close);

    final result = await probe.check(isCancelled: () => methods.isNotEmpty);
    expect(result, isNull);
    expect(methods, ['GET']);
  });

  test('isCancelled true before health or after auth returns null', () async {
    final methods = <String>[];
    final client = MockClient((request) async {
      methods.add(request.method);
      if (request.method == 'GET') return _jsonResponse({'ok': true}, 200);
      return _jsonResponse({'ok': true, 'server_time': unixTime}, 200);
    });
    final probe = CoordinatorProbe(
      loadContext: () async => (project: project, token: 'tok'),
      client: client,
    );
    addTearDown(probe.close);

    expect(await probe.check(isCancelled: () => true), isNull);
    expect(methods, isEmpty);

    expect(await probe.check(isCancelled: () => methods.length >= 2), isNull);
    expect(methods, ['GET', 'POST']);
  });

  test(
    'auth timeout, httpError, and socket failure after healthy check',
    () async {
      // Auth timeout.
      final neverAuth = Completer<http.Response>();
      final timeoutClient = MockClient((request) {
        if (request.method == 'GET') {
          return Future.value(_jsonResponse({'ok': true}, 200));
        }
        return neverAuth.future;
      });
      final timeoutProbe = CoordinatorProbe(
        loadContext: () async => (project: project, token: 'tok'),
        client: timeoutClient,
        authTimeout: const Duration(milliseconds: 30),
      );
      final sw = Stopwatch()..start();
      final timeoutResult = (await timeoutProbe.check())!;
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(500));
      expect(timeoutResult.reachable, isTrue);
      expect(timeoutResult.auth, CoordinatorAuthStatus.timeout);
      expect(timeoutResult.authHttpStatus, isNull);
      expect(timeoutResult.authRttMs, isNotNull);
      timeoutProbe.close();

      // 200 with ok != true.
      final okFalseClient = MockClient((request) async {
        if (request.method == 'GET') return _jsonResponse({'ok': true}, 200);
        return _jsonResponse({'ok': false, 'code': 'lowercase'}, 200);
      });
      final okFalseProbe = CoordinatorProbe(
        loadContext: () async => (project: project, token: 'tok'),
        client: okFalseClient,
      );
      final okFalse = (await okFalseProbe.check())!;
      expect(okFalse.reachable, isTrue);
      expect(okFalse.auth, CoordinatorAuthStatus.httpError);
      expect(okFalse.authHttpStatus, 200);
      expect(okFalse.authCode, '');
      okFalseProbe.close();

      // Socket error during whoami.
      final failAuthClient = MockClient((request) async {
        if (request.method == 'GET') return _jsonResponse({'ok': true}, 200);
        throw http.ClientException('socket closed');
      });
      final failAuthProbe = CoordinatorProbe(
        loadContext: () async => (project: project, token: 'tok'),
        client: failAuthClient,
      );
      final failAuth = (await failAuthProbe.check())!;
      expect(failAuth.reachable, isTrue);
      expect(failAuth.auth, CoordinatorAuthStatus.unreachable);
      expect(failAuth.authHttpStatus, isNull);
      failAuthProbe.close();
    },
  );

  test(
    'close handles double close, spares injected client, fails check safely',
    () async {
      final inner = MockClient((request) async {
        if (request.method == 'GET') return _jsonResponse({'ok': true}, 200);
        return _jsonResponse({'ok': true}, 200);
      });
      final tracker = _TrackingClient(inner);

      final probeA = CoordinatorProbe(
        loadContext: () async => (project: project, token: 'tok'),
        client: tracker,
      );
      probeA.close();
      probeA.close();
      expect(tracker.closed, isFalse);

      final afterClose = (await probeA.check())!;
      expect(afterClose.health, CoordinatorHealthStatus.unreachable);
      expect(afterClose.reachable, isFalse);
      expect(afterClose.httpResponded, isFalse);

      final probeB = CoordinatorProbe(
        loadContext: () async => (project: project, token: 'tok'),
        client: tracker,
      );
      addTearDown(probeB.close);
      final resultB = (await probeB.check())!;
      expect(resultB.reachable, isTrue);
      expect(resultB.auth, CoordinatorAuthStatus.verified);
      expect(tracker.closed, isFalse);

      // Internally owned client: close twice, then check fails safely.
      final ownedProbe = CoordinatorProbe(
        loadContext: () async => (project: project, token: 'tok'),
      );
      ownedProbe.close();
      ownedProbe.close();
      final ownedAfterClose = (await ownedProbe.check())!;
      expect(ownedAfterClose.health, CoordinatorHealthStatus.unreachable);
      expect(ownedAfterClose.reachable, isFalse);
      expect(ownedAfterClose.httpResponded, isFalse);
    },
  );
}
