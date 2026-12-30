import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// Only these errors reach the UI. Never display callback URLs, HTTP bodies
/// or native exceptions, which can contain account and credential information.
enum AuthProblem implements Exception {
  unavailable,
  browser,
  denied,
  cancelled,
  timeout,
  network,
  expired,
  invalid,
  storage,
  cleanup,
}

typedef Json = Map<String, dynamic>;

class AuthProject {
  AuthProject(String url, this.key) : origin = Uri.parse(url) {
    final local =
        origin.scheme == 'http' &&
        const {'127.0.0.1', 'localhost', '::1'}.contains(origin.host);
    if ((!local && origin.scheme != 'https') ||
        origin.host.isEmpty ||
        origin.userInfo.isNotEmpty ||
        origin.hasQuery ||
        origin.hasFragment ||
        (origin.path.isNotEmpty && origin.path != '/') ||
        !RegExp(r'^sb_publishable_[A-Za-z0-9_-]+$').hasMatch(key)) {
      throw AuthProblem.unavailable;
    }
  }
  final Uri origin;
  final String key;

  // Public client configuration only. Never embed a service or admin key.
  static final _defaultProject = AuthProject(
    'https://ayfuibribjgawvkhyxpj.supabase.co',
    'sb_publishable_o6pC27I-1AUuyes-t5m0nw_azbgkrz-',
  );

  static Future<AuthProject> load({File? configFile}) async {
    const url = String.fromEnvironment('supabase_url');
    const key = String.fromEnvironment('anon_key');
    try {
      // The build-time pair takes precedence. Never mix settings from
      // different projects or fall back to a URL found in a session file.
      if (url.isNotEmpty || key.isNotEmpty) return AuthProject(url, key);
      if (Platform.isAndroid || Platform.isIOS) return _defaultProject;
      final file =
          configFile ??
          File(
            "${xdgRoot('XDG_CONFIG_HOME', '.config')}/onagents/supabase.json",
          );
      final json = jsonDecode(await file.readAsString()) as Json;
      return AuthProject(
        json['supabase_url'] as String,
        json['anon_key'] as String,
      );
    } on PathNotFoundException {
      return _defaultProject;
    } catch (_) {
      throw AuthProblem.unavailable;
    }
  }

  Uri endpoint(String path, [Map<String, String>? query]) =>
      origin.replace(path: '/auth/v1/$path', queryParameters: query);
}

String xdgRoot(String name, String fallback) {
  final root = Platform.environment[name];
  if (root != null && root.startsWith('/')) return root;
  final home = Platform.environment['HOME'];
  if (home == null || !home.startsWith('/')) throw AuthProblem.storage;
  return '$home/$fallback';
}

String _urlSafe(List<int> bytes) => base64UrlEncode(bytes).replaceAll('=', '');

String newVerifier() {
  final random = Random.secure();
  return _urlSafe(List<int>.generate(48, (_) => random.nextInt(256)));
}

int get unixTime => DateTime.now().millisecondsSinceEpoch ~/ 1000;

String _field(Object? value) {
  if (value is! String ||
      value.trim().isEmpty ||
      value.contains(RegExp(r'\s'))) {
    throw AuthProblem.invalid;
  }
  return value;
}

/// Only trust Supabase-managed identity data. The editable user profile
/// cannot prove that an account has a linked GitHub identity.
String githubUser(Object? user) {
  if (user is! Json) throw AuthProblem.invalid;
  final metadata = user['app_metadata'];
  final identities = user['identities'];
  if (!(metadata is Json && metadata['provider'] == 'github') &&
      !(identities is List &&
          identities.any(
            (item) => item is Json && item['provider'] == 'github',
          ))) {
    throw AuthProblem.denied;
  }
  return _field(user['id']);
}

class GitHubAccount {
  const GitHubAccount(this.id, this.name, this.login);
  final String id, name, login;

  factory GitHubAccount.fromUser(Json user) {
    final id = githubUser(user);
    final data = user['user_metadata'];
    String text(String key) {
      final value = data is Json ? data[key] : null;
      return value is String ? value.trim() : '';
    }

    final login = text('user_name');
    final name = text('full_name');
    return GitHubAccount(
      id,
      name.isNotEmpty ? name : (login.isNotEmpty ? login : 'GitHub 用户'),
      login,
    );
  }
}

class AuthSession {
  AuthSession(this.id, this.access, this.refresh, this.expires);
  GitHubAccount? profile;
  final String id;
  final String access;
  final String refresh;
  final int expires;

  factory AuthSession.fromToken(Json json) {
    final now = unixTime;
    final expires = json['expires_at'];
    final ttl = json['expires_in'];
    final end = expires is int ? expires : now + (ttl is int ? ttl : 0);
    if (end <= now || end > now + 604800) throw AuthProblem.invalid;
    return AuthSession(
      githubUser(json['user']),
      _field(json['access_token']),
      _field(json['refresh_token']),
      end,
    )..profile = GitHubAccount.fromUser(json['user'] as Json);
  }

  factory AuthSession.fromDisk(Json json, AuthProject project) {
    if (json['provider'] != 'github' ||
        json['supabase_url'] != project.origin.origin ||
        json['anon_key'] != project.key ||
        json['expires_at'] is! int) {
      throw AuthProblem.invalid;
    }
    return AuthSession(
      _field(json['user_id']),
      _field(json['access_token']),
      _field(json['refresh_token']),
      json['expires_at'] as int,
    );
  }

  // Deliberately exclude GitHub provider tokens and all profile information.
  Json forDisk(AuthProject project) => {
    'provider': 'github',
    'supabase_url': project.origin.origin,
    'anon_key': project.key,
    'user_id': id,
    'access_token': access,
    'refresh_token': refresh,
    'expires_at': expires,
  };
}

class SupabaseAuth {
  SupabaseAuth(this.project, this.httpClient);
  final AuthProject project;
  final http.Client httpClient;

  Uri authorization(Uri redirect, String verifier) =>
      project.endpoint('authorize', {
        'provider': 'github',
        'redirect_to': redirect.toString(),
        'code_challenge': _urlSafe(
          sha256.convert(ascii.encode(verifier)).bytes,
        ),
        'code_challenge_method': 's256',
      });

  Future<AuthSession> exchange(
    Uri redirect,
    Uri callback,
    String verifier,
  ) async {
    if (callback.scheme != redirect.scheme ||
        callback.authority != redirect.authority ||
        callback.path != redirect.path ||
        callback.hasFragment) {
      throw AuthProblem.invalid;
    }
    final query = callback.queryParametersAll;
    if (query.containsKey('error') || query.containsKey('error_code')) {
      throw AuthProblem.denied;
    }
    final codes = query['code'];
    if (codes == null ||
        codes.length != 1 ||
        codes.single.length > 1024 ||
        query.containsKey('access_token') ||
        query.containsKey('refresh_token')) {
      throw AuthProblem.invalid;
    }
    return AuthSession.fromToken(
      await _request(
        project.endpoint('token', {'grant_type': 'pkce'}),
        payload: {'auth_code': _field(codes.single), 'code_verifier': verifier},
      ),
    );
  }

  Future<AuthSession> refresh(AuthSession session) async {
    final next = AuthSession.fromToken(
      await _request(
        project.endpoint('token', {'grant_type': 'refresh_token'}),
        payload: {'refresh_token': session.refresh},
      ),
    );
    if (next.id != session.id) throw AuthProblem.denied;
    return next;
  }

  Future<void> verify(AuthSession session) async {
    final user = await _request(
      project.endpoint('user'),
      access: session.access,
    );
    if (githubUser(user) != session.id) throw AuthProblem.denied;
    session.profile = GitHubAccount.fromUser(user);
  }

  Future<void> logout(AuthSession session) async {
    await _request(
      project.endpoint('logout', {'scope': 'local'}),
      access: session.access,
      payload: const {},
    );
  }

  Future<Json> _request(Uri uri, {String? access, Json? payload}) async {
    final request = http.Request(payload == null ? 'GET' : 'POST', uri)
      ..followRedirects = false
      ..headers['apikey'] = project.key
      ..headers['Accept'] = 'application/json';
    if (access != null) request.headers['Authorization'] = 'Bearer $access';
    if (payload != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(payload);
    }
    try {
      final result = await httpClient
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 15));
      if (result.statusCode == 401 ||
          result.statusCode == 403 ||
          (result.statusCode == 400 &&
              uri.queryParameters['grant_type'] == 'refresh_token')) {
        throw AuthProblem.expired;
      }
      if (result.statusCode >= 500 || result.statusCode == 429) {
        throw AuthProblem.network;
      }
      if (result.statusCode < 200 || result.statusCode >= 300) {
        throw AuthProblem.invalid;
      }
      if (result.statusCode == 204) return {};
      final body = jsonDecode(utf8.decode(result.bodyBytes));
      if (body is! Json) throw AuthProblem.invalid;
      return body;
    } on AuthProblem {
      rethrow;
    } on FormatException {
      throw AuthProblem.invalid;
    } catch (_) {
      throw AuthProblem.network;
    }
  }
}
