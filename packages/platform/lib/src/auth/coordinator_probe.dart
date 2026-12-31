import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'github_auth.dart';
import 'supabase.dart';

typedef CoordinatorContext = ({AuthProject project, String? token});

enum CoordinatorHealthStatus {
  /// HTTP 200 and decoded JSON map has `ok == true`.
  reachable,

  /// Got an HTTP response, but non-200 or body not `ok: true`.
  httpError,

  /// TimeoutException before response completed; no HTTP response received.
  timeout,

  /// Config load or socket/client error; no HTTP response received.
  unreachable,
}

enum CoordinatorAuthStatus {
  /// Token missing or health not reachable; `net.whoami` not attempted.
  notChecked,

  /// `net.whoami` 200 and `ok == true`.
  verified,

  /// HTTP 401.
  unauthorized,

  /// HTTP 403.
  forbidden,

  /// HTTP 503 (for example `AUTH_UNAVAILABLE`); coordinator itself was reached.
  dependencyUnavailable,

  /// Other HTTP status or 200 with `ok != true`.
  httpError,

  /// Timeout during `net.whoami` after health succeeded.
  timeout,

  /// Socket/client error during `net.whoami`.
  unreachable,
}

class CoordinatorProbeResult {
  const CoordinatorProbeResult({
    required this.checkedAt,
    required this.health,
    this.healthHttpStatus,
    this.healthRttMs,
    this.auth = CoordinatorAuthStatus.notChecked,
    this.authHttpStatus,
    this.authRttMs,
    this.authCode = '',
    this.clockSkewSeconds,
  });

  /// Local time when the probe finished (or aborted early).
  final DateTime checkedAt;
  final CoordinatorHealthStatus health;
  final int? healthHttpStatus;
  final int? healthRttMs;
  final CoordinatorAuthStatus auth;
  final int? authHttpStatus;
  final int? authRttMs;

  /// Sanitized machine code matching `^[A-Z0-9_]{1,48}$`, otherwise empty.
  final String authCode;
  final int? clockSkewSeconds;

  bool get reachable => health == CoordinatorHealthStatus.reachable;
  bool get httpResponded => healthHttpStatus != null;
}

extension _CoordinatorLoginContext on GitHubLogin {
  Future<CoordinatorContext> coordinatorContext(String owner) async {
    final project = await loadProject();
    String? token;
    try {
      final stored = await platform.read();
      if (stored != null) {
        final session = AuthSession.fromDisk(stored, project);
        if (session.id == owner && session.expires > unixTime) {
          token = session.access;
        }
      }
    } catch (_) {}
    return (project: project, token: token);
  }
}

class CoordinatorProbe {
  CoordinatorProbe({
    required this.loadContext,
    http.Client? client,
    this.healthTimeout = const Duration(seconds: 6),
    this.authTimeout = const Duration(seconds: 8),
  }) : _client = client,
       _ownsClient = client == null;

  final Future<CoordinatorContext> Function() loadContext;
  final Duration healthTimeout;
  final Duration authTimeout;
  http.Client? _client;
  final bool _ownsClient;
  bool _closed = false;

  http.Client get _effectiveClient => _client ??= http.Client();

  static final _codePattern = RegExp(r'^[A-Z0-9_]{1,48}$');

  factory CoordinatorProbe.fromLogin(GitHubLogin login, String owner) {
    return CoordinatorProbe(loadContext: () => login.coordinatorContext(owner));
  }

  Future<CoordinatorProbeResult?> check({bool Function()? isCancelled}) async {
    bool cancelled() => isCancelled?.call() ?? false;

    if (cancelled()) return null;
    if (_closed) {
      return CoordinatorProbeResult(
        checkedAt: DateTime.now(),
        health: CoordinatorHealthStatus.unreachable,
      );
    }

    final CoordinatorContext context;
    try {
      context = await loadContext();
    } catch (_) {
      if (cancelled()) return null;
      return CoordinatorProbeResult(
        checkedAt: DateTime.now(),
        health: CoordinatorHealthStatus.unreachable,
      );
    }
    if (cancelled()) return null;

    final healthWatch = Stopwatch()..start();
    var health = CoordinatorHealthStatus.unreachable;
    int? healthHttpStatus;
    int? healthRttMs;
    try {
      final request =
          http.Request(
              'GET',
              context.project.origin.replace(
                path: '/functions/v1/coordinator/health',
              ),
            )
            ..followRedirects = false
            ..headers['apikey'] = context.project.key;
      final response = await _effectiveClient
          .send(request)
          .then(http.Response.fromStream)
          .timeout(healthTimeout);
      healthWatch.stop();
      healthRttMs = healthWatch.elapsedMilliseconds;
      healthHttpStatus = response.statusCode;
      final body = _decodeObject(response.bodyBytes);
      health = response.statusCode == 200 && body?['ok'] == true
          ? CoordinatorHealthStatus.reachable
          : CoordinatorHealthStatus.httpError;
    } on TimeoutException {
      healthWatch.stop();
      healthRttMs = healthWatch.elapsedMilliseconds;
      health = CoordinatorHealthStatus.timeout;
    } catch (_) {
      healthWatch.stop();
      healthRttMs = healthWatch.elapsedMilliseconds;
      health = CoordinatorHealthStatus.unreachable;
    }

    if (cancelled()) return null;

    var auth = CoordinatorAuthStatus.notChecked;
    int? authHttpStatus;
    int? authRttMs;
    var authCode = '';
    int? clockSkewSeconds;

    final token = context.token;
    if (health == CoordinatorHealthStatus.reachable &&
        token != null &&
        token.isNotEmpty &&
        !_closed) {
      final authWatch = Stopwatch()..start();
      try {
        final request =
            http.Request(
                'POST',
                context.project.origin.replace(
                  path: '/functions/v1/coordinator',
                ),
              )
              ..followRedirects = false
              ..headers.addAll({
                'apikey': context.project.key,
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              })
              ..body = jsonEncode({'action': 'net.whoami'});
        final response = await _effectiveClient
            .send(request)
            .then(http.Response.fromStream)
            .timeout(authTimeout);
        authWatch.stop();
        authRttMs = authWatch.elapsedMilliseconds;
        authHttpStatus = response.statusCode;
        final body = _decodeObject(response.bodyBytes);
        final code = body?['code'];
        authCode = code is String && _codePattern.hasMatch(code) ? code : '';
        if (response.statusCode == 200 && body?['ok'] == true) {
          auth = CoordinatorAuthStatus.verified;
          final serverTime = body?['server_time'];
          if (serverTime is int) {
            clockSkewSeconds =
                serverTime - (DateTime.now().millisecondsSinceEpoch ~/ 1000);
          }
        } else if (response.statusCode == 401) {
          auth = CoordinatorAuthStatus.unauthorized;
        } else if (response.statusCode == 403) {
          auth = CoordinatorAuthStatus.forbidden;
        } else if (response.statusCode == 503) {
          auth = CoordinatorAuthStatus.dependencyUnavailable;
        } else {
          auth = CoordinatorAuthStatus.httpError;
        }
      } on TimeoutException {
        authWatch.stop();
        authRttMs = authWatch.elapsedMilliseconds;
        auth = CoordinatorAuthStatus.timeout;
      } catch (_) {
        authWatch.stop();
        authRttMs = authWatch.elapsedMilliseconds;
        auth = CoordinatorAuthStatus.unreachable;
      }
    }

    if (cancelled()) return null;
    return CoordinatorProbeResult(
      checkedAt: DateTime.now(),
      health: health,
      healthHttpStatus: healthHttpStatus,
      healthRttMs: healthRttMs,
      auth: auth,
      authHttpStatus: authHttpStatus,
      authRttMs: authRttMs,
      authCode: authCode,
      clockSkewSeconds: clockSkewSeconds,
    );
  }

  void close() {
    if (_closed) return;
    _closed = true;
    if (_ownsClient) _client?.close();
  }
}

Map<String, dynamic>? _decodeObject(List<int> bytes) {
  try {
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return null;
  } catch (_) {
    return null;
  }
}
