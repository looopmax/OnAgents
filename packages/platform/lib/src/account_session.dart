import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'host_data.dart';

/// Local Supabase session matching the Rust `SessionFile` in
/// crates/network/src/account.rs and tool/supabase_login.py.
class SupabaseSession {
  const SupabaseSession({
    required this.supabaseUrl,
    required this.anonKey,
    required this.refreshToken,
    required this.accessToken,
    required this.expiresAt,
    required this.userId,
  });

  final String supabaseUrl;
  final String anonKey;
  final String refreshToken;
  final String accessToken;
  final int expiresAt;
  final String userId;

  Map<String, dynamic> toJson() => {
    'supabase_url': supabaseUrl,
    'anon_key': anonKey,
    'refresh_token': refreshToken,
    'access_token': accessToken,
    'expires_at': expiresAt,
    'user_id': userId,
  };

  factory SupabaseSession.fromJson(Map<String, dynamic> json) =>
      SupabaseSession(
        supabaseUrl: json['supabase_url'] as String? ?? '',
        anonKey: json['anon_key'] as String? ?? '',
        refreshToken: json['refresh_token'] as String? ?? '',
        accessToken: json['access_token'] as String? ?? '',
        expiresAt: (json['expires_at'] as num?)?.toInt() ?? 0,
        userId: json['user_id'] as String? ?? '',
      );

  bool get expired =>
      expiresAt > 0 &&
      DateTime.now().millisecondsSinceEpoch ~/ 1000 >= expiresAt;

  /// Reads the display-only `email` claim from the access token JWT.
  String? get email {
    final parts = accessToken.split('.');
    if (parts.length < 2) return null;
    try {
      final payload = utf8.decode(
        base64Url.decode(base64Url.normalize(parts[1])),
      );
      final decoded = jsonDecode(payload);
      if (decoded is Map) {
        final value = decoded['email'];
        if (value is String && value.trim().isNotEmpty) return value.trim();
      }
    } catch (_) {}
    return null;
  }
}

class SupabaseLoginResult {
  const SupabaseLoginResult({this.session, this.error, this.status = 0});
  final SupabaseSession? session;
  final String? error;
  final int status;
  bool get ok => session != null;
}

bool allowedSupabaseUrl(String raw) {
  final parsed = Uri.tryParse(raw.trim());
  if (parsed == null || parsed.host.isEmpty) return false;
  if (parsed.scheme == 'https') return true;
  if (parsed.scheme == 'http') {
    return const {
      '127.0.0.1',
      'localhost',
      '::1',
      '[::1]',
    }.contains(parsed.host);
  }
  return false;
}

String _normalizeBaseUrl(String raw) {
  var base = raw.trim();
  while (base.endsWith('/')) {
    base = base.substring(0, base.length - 1);
  }
  return base;
}

String _errorDetail(String body, String? secret) {
  var detail = '';
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map) {
      final candidate =
          decoded['error_description'] ??
          decoded['msg'] ??
          decoded['error'] ??
          decoded['message'];
      if (candidate != null) detail = candidate.toString().trim();
    }
  } catch (_) {}
  if (detail.isEmpty) {
    detail = body.replaceAll(RegExp(r'\s+'), ' ').trim();
  }
  if (secret != null && secret.isNotEmpty) {
    detail = detail.replaceAll(secret, '***');
  }
  if (detail.length > 240) detail = '${detail.substring(0, 240)}…';
  return detail.isEmpty ? '请求被拒绝' : detail;
}

/// Logs in to Supabase Auth using email/password or an existing refresh token.
/// Tokens are only returned in memory; call [saveSupabaseSession] to persist.
Future<SupabaseLoginResult> loginSupabase({
  required String url,
  required String anonKey,
  String? email,
  String? password,
  String? refreshToken,
  Duration timeout = const Duration(seconds: 15),
}) async {
  final base = _normalizeBaseUrl(url);
  if (!allowedSupabaseUrl(base)) {
    return const SupabaseLoginResult(
      error: 'Supabase URL 必须为 HTTPS；仅本机调试允许 http://127.0.0.1、localhost 或 ::1',
    );
  }
  final key = anonKey.trim();
  if (key.isEmpty) {
    return const SupabaseLoginResult(error: '请填写 Supabase Publishable Key');
  }
  final useRefresh = refreshToken != null && refreshToken.trim().isNotEmpty;
  final mail = email?.trim() ?? '';
  final pass = password ?? '';
  if (!useRefresh && (mail.isEmpty || pass.isEmpty)) {
    return const SupabaseLoginResult(error: '请填写邮箱和密码');
  }
  final grant = useRefresh ? 'refresh_token' : 'password';
  final payload = useRefresh
      ? {'refresh_token': refreshToken.trim()}
      : {'email': mail, 'password': pass};
  final uri = Uri.parse('$base/auth/v1/token?grant_type=$grant');
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final req = await client.postUrl(uri);
    req.headers.contentType = ContentType.json;
    req.headers.set('apikey', key);
    req.headers.set('accept', 'application/json');
    req.add(utf8.encode(jsonEncode(payload)));
    final resp = await req.close().timeout(timeout);
    final text = await utf8.decoder.bind(resp).join().timeout(timeout);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      final detail = _errorDetail(text, pass);
      return SupabaseLoginResult(
        error: '登录失败（HTTP ${resp.statusCode}）：$detail',
        status: resp.statusCode,
      );
    }
    final decoded = jsonDecode(text);
    if (decoded is! Map) {
      return const SupabaseLoginResult(error: 'Supabase 返回了无法识别的响应');
    }
    final user = decoded['user'];
    final userId = user is Map
        ? (user['id']?.toString() ?? '')
        : (decoded['user_id']?.toString() ?? '');
    final refresh = decoded['refresh_token']?.toString() ?? '';
    final access = decoded['access_token']?.toString() ?? '';
    if (userId.isEmpty || refresh.isEmpty || access.isEmpty) {
      return const SupabaseLoginResult(error: 'Supabase 返回的会话缺少必要字段');
    }
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final expiresIn = (decoded['expires_in'] as num?)?.toInt() ?? 3600;
    final expiresAt =
        (decoded['expires_at'] as num?)?.toInt() ?? now + expiresIn;
    return SupabaseLoginResult(
      status: resp.statusCode,
      session: SupabaseSession(
        supabaseUrl: base,
        anonKey: key,
        refreshToken: refresh,
        accessToken: access,
        expiresAt: expiresAt,
        userId: userId,
      ),
    );
  } on TimeoutException {
    return const SupabaseLoginResult(error: '连接 Supabase 超时，请检查网络和服务器地址');
  } catch (e) {
    return SupabaseLoginResult(error: '无法连接 Supabase：$e');
  } finally {
    client.close(force: true);
  }
}

Future<SupabaseSession?> loadSupabaseSession({String? dataDirOverride}) async {
  final dir = resolveHostDataDir(override: dataDirOverride);
  if (dir == null) return null;
  final path = '$dir/supabase-account.json';
  try {
    final type = FileSystemEntity.typeSync(path, followLinks: false);
    if (type != FileSystemEntityType.file) return null;
    if (!Platform.isWindows) {
      final stat = FileStat.statSync(path);
      if (stat.mode & 0x3f != 0) return null;
    }
    final decoded = jsonDecode(File(path).readAsStringSync());
    if (decoded is! Map) return null;
    final session = SupabaseSession.fromJson(
      Map<String, dynamic>.from(decoded),
    );
    if (session.supabaseUrl.trim().isEmpty ||
        session.anonKey.trim().isEmpty ||
        session.refreshToken.trim().isEmpty ||
        session.userId.trim().isEmpty) {
      return null;
    }
    return session;
  } catch (_) {
    return null;
  }
}

bool _hasAdjacentHost() => File(
  '${File(Platform.resolvedExecutable).parent.path}/onagents-host',
).existsSync();

String? _chmod(String path, int mode) {
  if (Platform.isWindows) return null;
  final result = Process.runSync('chmod', [mode.toRadixString(8), path]);
  if (result.exitCode != 0) {
    return '设置文件权限失败：${result.stderr}'.trim();
  }
  return null;
}

Future<String?> saveSupabaseSession(
  SupabaseSession session, {
  String? dataDirOverride,
}) async {
  final base = _normalizeBaseUrl(session.supabaseUrl);
  if (!allowedSupabaseUrl(base)) {
    return 'Supabase URL 必须为 HTTPS；仅本机调试允许 http://127.0.0.1、localhost 或 ::1';
  }
  if (session.anonKey.trim().isEmpty ||
      session.refreshToken.trim().isEmpty ||
      session.accessToken.trim().isEmpty ||
      session.userId.trim().isEmpty) {
    return '会话缺少必要字段';
  }
  if (dataDirOverride == null && !_hasAdjacentHost()) {
    return '未找到相邻本机 Host，无法写入账号会话';
  }
  final dir = resolveHostDataDir(override: dataDirOverride);
  if (dir == null) return '无法确定本机 Host 数据目录';
  final target = '$dir/supabase-account.json';
  final existing = FileSystemEntity.typeSync(target, followLinks: false);
  if (existing != FileSystemEntityType.notFound &&
      existing != FileSystemEntityType.file) {
    return '会话路径不是普通文件';
  }
  final tmpPath =
      '$dir/.supabase-account-$pid-${DateTime.now().microsecondsSinceEpoch}.tmp';
  try {
    final directory = Directory(dir);
    if (!directory.existsSync()) directory.createSync(recursive: true);
    final dirError = _chmod(dir, 0x1c0);
    if (dirError != null) return dirError;
    final json = const JsonEncoder.withIndent('  ').convert({
      ...session.toJson(),
      'supabase_url': base,
      'anon_key': session.anonKey.trim(),
    });
    final tmp = File(tmpPath);
    tmp.writeAsStringSync('$json\n', flush: true);
    final tmpError = _chmod(tmpPath, 0x180);
    if (tmpError != null) {
      if (tmp.existsSync()) tmp.deleteSync();
      return tmpError;
    }
    tmp.renameSync(target);
    final targetError = _chmod(target, 0x180);
    if (targetError != null) return targetError;
    return null;
  } catch (e) {
    try {
      final tmp = File(tmpPath);
      if (tmp.existsSync()) tmp.deleteSync();
    } catch (_) {}
    return '$e';
  }
}

Future<String?> clearSupabaseSession({String? dataDirOverride}) async {
  final dir = resolveHostDataDir(override: dataDirOverride);
  if (dir == null) return '无法确定本机 Host 数据目录';
  final path = '$dir/supabase-account.json';
  try {
    final type = FileSystemEntity.typeSync(path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return null;
    if (type == FileSystemEntityType.directory) return '无法删除会话路径：它不是文件';
    File(path).deleteSync();
    return null;
  } catch (e) {
    return '$e';
  }
}
