import 'dart:convert';
import 'dart:io';

import 'host_data.dart';
import 'private_store.dart';

/// Model provider configuration shared between the Settings UI and local Host.
/// JSON keys match apps/host/src/desktop/provider.rs (model-provider.json).
class ModelProviderSettings {
  ModelProviderSettings({
    this.providerName = '',
    this.providers = const [],
    this.mode = 'openai',
    this.baseUrl = 'https://api.openai.com/v1',
    this.apiKey = '',
    this.model = 'gpt-4o-mini',
    this.temperature = 0.7,
    this.maxTokens = 1024,
    this.timeoutSecs = 180,
  });

  final String providerName;
  // The active provider lives at the root for compatibility with the Host.
  final List<ModelProviderSettings> providers;
  String get displayName => providerName.isNotEmpty
      ? providerName
      : Uri.tryParse(baseUrl)?.host ?? '自定义接口';

  ModelProviderSettings withProviders(
    List<ModelProviderSettings> others, {
    String? selectedMode,
  }) => ModelProviderSettings(
    providerName: providerName,
    providers: List.unmodifiable(others),
    mode: selectedMode ?? mode,
    baseUrl: baseUrl,
    apiKey: apiKey,
    model: model,
    temperature: temperature,
    maxTokens: maxTokens,
    timeoutSecs: timeoutSecs,
  );

  /// Position zero is active. A negative position appends a new provider.
  ModelProviderSettings editProvider(
    int position,
    ModelProviderSettings entry, {
    required bool activate,
  }) {
    final rest = [...providers];
    if (position > 0) rest.removeAt(position - 1);
    if (position == 0 || apiKey.isEmpty) return entry.withProviders(rest);
    if (activate) return entry.withProviders([withProviders([]), ...rest]);
    rest.insert(
      position < 0 ? rest.length : position - 1,
      entry.withProviders([]),
    );
    return withProviders(rest);
  }

  String mode;
  String baseUrl;
  String apiKey;
  String model;
  double temperature;
  int maxTokens;
  int timeoutSecs;

  Map<String, dynamic> toJson() => {
    'provider_name': providerName,
    'mode': mode,
    'base_url': baseUrl,
    'model': model,
    'temperature': temperature,
    'max_tokens': maxTokens,
    'timeout_secs': timeoutSecs,
  };

  // Only private persistence and the authenticated model request need this.
  Map<String, dynamic> _record() => {...toJson(), 'api_key': apiKey};
  Map<String, dynamic> _forStorage() => {
    ..._record(),
    'providers': [for (final p in providers) p._record()..remove('mode')],
  };

  factory ModelProviderSettings.fromJson(Map<String, dynamic> j) =>
      ModelProviderSettings(
        providerName: j['provider_name'] as String? ?? '',
        providers: [
          for (final p in j['providers'] as List? ?? const [])
            ModelProviderSettings.fromJson({
              ...p as Map<String, dynamic>,
              'providers': null,
            }),
        ],
        mode: j['mode'] == 'local_gguf' ? 'local_gguf' : 'openai',
        baseUrl: j['base_url'] as String? ?? 'https://api.openai.com/v1',
        apiKey: j['api_key'] as String? ?? '',
        model: j['model'] as String? ?? 'gpt-4o-mini',
        temperature: (j['temperature'] as num?)?.toDouble() ?? 0.7,
        maxTokens: (j['max_tokens'] as num?)?.toInt() ?? 1024,
        timeoutSecs: (j['timeout_secs'] as num?)?.toInt() ?? 180,
      );

  String get chatUrl {
    final b = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (b.endsWith('/chat/completions')) return b;
    final idx = b.indexOf('://');
    final after = idx >= 0 ? b.substring(idx + 3) : b;
    if (!after.contains('/')) return '$b/v1/chat/completions';
    return '$b/chat/completions';
  }
}

Future<ModelProviderSettings> loadModelProviderSettings({
  String? dataDirOverride,
}) async {
  if (Platform.isIOS && dataDirOverride == null) return ModelProviderSettings();
  final dir = resolveHostDataDir(override: dataDirOverride);
  if (dir == null) return ModelProviderSettings();
  final file = File('$dir/model-provider.json');
  if (!await file.exists()) return ModelProviderSettings();
  if (Platform.isMacOS && dataDirOverride == null) {
    try {
      final value = await privateStore('read_provider');
      return value == null
          ? ModelProviderSettings()
          : ModelProviderSettings.fromJson(value);
    } catch (_) {
      throw const PrivateStoreUnavailable();
    }
  }
  try {
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is Map) {
      return ModelProviderSettings.fromJson(Map<String, dynamic>.from(decoded));
    }
  } catch (_) {}
  return ModelProviderSettings();
}

Future<String?> saveModelProviderSettings(
  ModelProviderSettings s, {
  String? dataDirOverride,
}) async {
  if (Platform.isIOS && dataDirOverride == null) return '此设备不提供模型接口设置。';

  if (s.mode != 'openai' && s.mode != 'local_gguf') return '无效的模型模式';
  if (s.mode == 'openai') {
    if (s.baseUrl.trim().isEmpty ||
        s.model.trim().isEmpty ||
        s.apiKey.trim().isEmpty) {
      return '请填写完整的 Base URL、模型名称与 API Key（本地免鉴权服务可填占位值）';
    }
    final uri = Uri.tryParse(s.baseUrl);
    if (uri == null ||
        !{'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return '请填写有效的 HTTP 或 HTTPS 模型服务地址。';
    }
  }
  if (s.maxTokens < 16 || s.maxTokens > 8192) {
    return 'max_tokens 需在 16 到 8192 之间';
  }
  if (s.timeoutSecs < 5 || s.timeoutSecs > 900) return '超时秒数需在 5 到 900 之间';
  if (s.temperature < 0 || s.temperature > 2) return 'temperature 需在 0 到 2 之间';

  if (Platform.isMacOS && dataDirOverride == null) {
    try {
      final record = s._forStorage();
      if (utf8.encode(jsonEncode({'save_provider': record})).length > 65536) {
        return '接口配置超过本机存储限制，请缩短配置或移除不用的服务商。';
      }
      await privateStore('save_provider', record);
      return null;
    } catch (_) {
      return const PrivateStoreUnavailable().toString();
    }
  }
  final host = File(
    '${File(Platform.resolvedExecutable).parent.path}/onagents-host',
  );
  if (dataDirOverride == null && !host.existsSync()) {
    return '未找到相邻本机 Host，无法写入模型设置';
  }

  final dir = resolveHostDataDir(override: dataDirOverride);
  if (dir == null) return '无法确定本机 Host 数据目录';
  try {
    final d = Directory(dir);
    if (!d.existsSync()) await d.create(recursive: true);
    if (await FileSystemEntity.type(dir, followLinks: false) !=
            FileSystemEntityType.directory ||
        (await Process.run('/bin/chmod', ['700', dir])).exitCode != 0) {
      return '无法保护本机模型配置目录。';
    }
    final target = File('$dir/model-provider.json');
    final stage = await d.createTemp('.provider-');
    try {
      final tmp = await File('${stage.path}/config').create(exclusive: true);
      if ((await Process.run('/bin/chmod', ['600', tmp.path])).exitCode != 0) {
        return '无法保护本机模型密钥。';
      }
      await tmp.writeAsString(jsonEncode(s._forStorage()), flush: true);
      await tmp.rename(target.path);
    } finally {
      await stage.delete(recursive: true);
    }
    return null;
  } catch (_) {
    return '无法写入模型设置，请检查本机存储权限。';
  }
}

Future<String?> removeModelProviderSettings({String? dataDirOverride}) async {
  try {
    if (Platform.isMacOS && dataDirOverride == null) {
      await privateStore('remove_provider');
    } else {
      final dir = resolveHostDataDir(override: dataDirOverride);
      if (dir == null) return '无法确定本机配置目录。';
      final file = File('$dir/model-provider.json');
      if (await file.exists()) await file.delete();
    }
    return null;
  } catch (_) {
    return '无法移除接口，请检查钥匙串和存储权限。';
  }
}

/// Never interpolate a provider error body, request path or raw headers.
String modelRateLimitMessage(
  ModelProviderSettings provider,
  Uri endpoint,
  HttpHeaders headers, {
  required bool catalog,
}) {
  final key = provider.apiKey.trim();
  final unsafe = RegExp(
    r'[\x00-\x1f\x7f-\x9f\u2028-\u202e\u2066-\u2069?#@]|://|bearer\s|(?:^|\s)sk-',
    caseSensitive: false,
  );
  String safe(String value, String fallback) {
    if (value.trim().isEmpty ||
        value.length > 512 ||
        unsafe.hasMatch(value) ||
        (key.isNotEmpty && value.contains(key))) {
      return fallback;
    }
    return value.trim();
  }

  final host = safe(endpoint.host, '已隐藏');
  final origin = host == '已隐藏' ? host : endpoint.origin;
  final name = safe(provider.providerName, host);
  final model = safe(provider.model, '已隐藏');
  final retry = headers[HttpHeaders.retryAfterHeader];
  final raw = retry?.length == 1 ? retry!.single.trim() : '';
  final seconds = RegExp(r'^[0-9]{1,10}$').hasMatch(raw)
      ? int.tryParse(raw)
      : null;
  return [
    catalog
        ? '获取模型列表失败（HTTP 429）。请求过于频繁，请稍后重试。'
        : '模型接口返回 HTTP 429。模型接口限流，请稍后重试或查看服务额度。',
    '服务商：$name',
    '服务地址：$origin',
    catalog ? '操作：获取模型列表' : '模型：$model',
    if (seconds != null && raw != key) '建议重试：$seconds 秒后',
  ].join('\n');
}

/// Performs a real OpenAI-compatible streaming (`stream: true`) chat request
/// and collects SSE `delta.content` chunks until `[DONE]`. Never exposes API key.
Future<Map<String, dynamic>> testOpenAiModelConnection(
  ModelProviderSettings settings,
) async {
  final s = settings.withProviders(const []);
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = await client.openUrl('POST', Uri.parse(s.chatUrl));
    req.followRedirects = false;
    req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
    req.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
    if (s.apiKey.trim().isNotEmpty) {
      req.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${s.apiKey.trim()}',
      );
    }
    req.add(
      utf8.encode(
        jsonEncode({
          'model': s.model.trim(),
          'messages': [
            {'role': 'user', 'content': '请只回复两个字：正常'},
          ],
          'max_tokens': 32,
          'temperature': 0.0,
          'stream': true,
        }),
      ),
    );
    final resp = await req.close().timeout(
      Duration(seconds: s.timeoutSecs.clamp(5, 900)),
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return {
        'ok': false,
        'status': resp.statusCode,
        'message': resp.statusCode == HttpStatus.tooManyRequests
            ? modelRateLimitMessage(s, req.uri, resp.headers, catalog: false)
            : 'HTTP ${resp.statusCode}',
      };
    }
    final sb = StringBuffer();
    final buf = <int>[];
    var done = false;
    final timeout = Duration(seconds: s.timeoutSecs.clamp(5, 900));
    await for (final chunk in resp.timeout(timeout)) {
      buf.addAll(chunk);
      if (buf.length > 65536 || sb.length > 8192) break;
      while (true) {
        final nl = buf.indexOf(10);
        if (nl < 0) break;
        final lineBytes = buf.sublist(0, nl);
        buf.removeRange(0, nl + 1);
        final line = utf8.decode(lineBytes, allowMalformed: true).trim();
        if (!line.startsWith('data:')) continue;
        final data = line.substring(5).trimLeft();
        if (data == '[DONE]') {
          done = true;
          break;
        }
        if (done) continue;
        try {
          final v = jsonDecode(data) as Map<String, dynamic>;
          final choices = v['choices'] as List?;
          final delta = (choices != null && choices.isNotEmpty)
              ? (choices.first as Map)['delta'] as Map?
              : null;
          final piece = delta?['content']?.toString() ?? '';
          if (piece.isNotEmpty) sb.write(piece);
        } catch (_) {}
      }
      if (done) break;
    }
    final text = sb.toString().trim();
    return {
      'ok': text.isNotEmpty,
      'status': resp.statusCode,
      'message': text.isEmpty
          ? '流式接口未返回正文'
          : s.apiKey.trim().isEmpty
          ? text
          : text.replaceAll(s.apiKey.trim(), '***'),
    };
  } catch (_) {
    return {'ok': false, 'status': 0, 'message': '无法连接到模型服务。'};
  } finally {
    client.close(force: true);
  }
}
