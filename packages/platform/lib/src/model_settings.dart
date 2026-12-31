import 'dart:convert';
import 'dart:io';

import 'private_store.dart';

/// Model provider configuration shared between the Settings UI and local Host.
/// JSON keys match apps/host/src/desktop/provider.rs (model-provider.json).
class ModelProviderSettings {
  ModelProviderSettings({
    this.mode = 'openai',
    this.baseUrl = 'https://api.openai.com/v1',
    this.apiKey = '',
    this.model = 'gpt-4o-mini',
    this.temperature = 0.7,
    this.maxTokens = 1024,
    this.timeoutSecs = 180,
  });

  String mode;
  String baseUrl;
  String apiKey;
  String model;
  double temperature;
  int maxTokens;
  int timeoutSecs;

  Map<String, dynamic> toJson() => {
    'mode': mode,
    'base_url': baseUrl,
    'model': model,
    'temperature': temperature,
    'max_tokens': maxTokens,
    'timeout_secs': timeoutSecs,
  };

  // Only private persistence and the authenticated model request need this.
  Map<String, dynamic> _forStorage() => {...toJson(), 'api_key': apiKey};

  factory ModelProviderSettings.fromJson(Map<String, dynamic> j) =>
      ModelProviderSettings(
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

String? _resolveDir(String? dataDirOverride) {
  if (dataDirOverride != null) return dataDirOverride;
  final home = Platform.environment['HOME'];
  final xdg = Platform.environment['XDG_DATA_HOME'];
  if (xdg != null && xdg.startsWith('/')) return '$xdg/onagents';
  if (home != null && home.startsWith('/')) {
    return '$home/.local/share/onagents';
  }
  return null;
}

Future<ModelProviderSettings> loadModelProviderSettings({
  String? dataDirOverride,
}) async {
  if (Platform.isIOS && dataDirOverride == null) return ModelProviderSettings();
  final dir = _resolveDir(dataDirOverride);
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
      await privateStore('save_provider', s._forStorage());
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

  final dir = _resolveDir(dataDirOverride);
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
      final dir = _resolveDir(dataDirOverride);
      if (dir == null) return '无法确定本机配置目录。';
      final file = File('$dir/model-provider.json');
      if (await file.exists()) await file.delete();
    }
    return null;
  } catch (_) {
    return '无法移除接口，请检查钥匙串和存储权限。';
  }
}

/// Performs a real OpenAI-compatible streaming (`stream: true`) chat request
/// and collects SSE `delta.content` chunks until `[DONE]`. Never exposes API key.
Future<Map<String, dynamic>> testOpenAiModelConnection(
  ModelProviderSettings s,
) async {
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
        'message': 'HTTP ${resp.statusCode}',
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
