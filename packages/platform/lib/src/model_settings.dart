import 'dart:convert';
import 'dart:io';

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
        'api_key': apiKey,
        'model': model,
        'temperature': temperature,
        'max_tokens': maxTokens,
        'timeout_secs': timeoutSecs,
      };

  factory ModelProviderSettings.fromJson(Map<String, dynamic> j) => ModelProviderSettings(
        mode: j['mode'] as String? ?? 'openai',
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
  if (home != null && home.startsWith('/')) return '$home/.local/share/onagents';
  return null;
}

Future<ModelProviderSettings> loadModelProviderSettings({String? dataDirOverride}) async {
  final dir = _resolveDir(dataDirOverride);
  if (dir == null) return ModelProviderSettings();
  final file = File('$dir/model-provider.json');
  try {
    if (!await file.exists()) return ModelProviderSettings();
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is Map) return ModelProviderSettings.fromJson(Map<String, dynamic>.from(decoded));
  } catch (_) {}
  return ModelProviderSettings();
}

Future<String?> saveModelProviderSettings(
  ModelProviderSettings s, {
  String? dataDirOverride,
}) async {
  if (s.mode != 'openai' && s.mode != 'local_gguf') return '无效的模型模式';
  if (s.mode == 'openai') {
    if (s.baseUrl.trim().isEmpty || s.model.trim().isEmpty || s.apiKey.trim().isEmpty) {
      return '请填写完整的 Base URL、模型名称与 API Key（本地免鉴权服务可填占位值）';
    }
    if (!s.chatUrl.startsWith('http://') && !s.chatUrl.startsWith('https://')) {
      return 'Base URL 需以 http:// 或 https:// 开头';
    }
  }
  if (s.maxTokens < 16 || s.maxTokens > 8192) return 'max_tokens 需在 16 到 8192 之间';
  if (s.timeoutSecs < 5 || s.timeoutSecs > 900) return '超时秒数需在 5 到 900 之间';
  if (s.temperature < 0 || s.temperature > 2) return 'temperature 需在 0 到 2 之间';

  final host = File('${File(Platform.resolvedExecutable).parent.path}/onagents-host');
  if (dataDirOverride == null && !host.existsSync()) return '未找到相邻本机 Host，无法写入模型设置';

  final dir = _resolveDir(dataDirOverride);
  if (dir == null) return '无法确定本机 Host 数据目录';
  try {
    final d = Directory(dir);
    if (!d.existsSync()) await d.create(recursive: true);
    await Process.run('chmod', ['700', dir]);
    final target = File('$dir/model-provider.json');
    final tmp = File('$dir/.provider-$pid-${DateTime.now().microsecondsSinceEpoch}.tmp');
    await tmp.writeAsString(jsonEncode(s.toJson()), flush: true);
    await Process.run('chmod', ['600', tmp.path]);
    await tmp.rename(target.path);
    await Process.run('chmod', ['600', target.path]);
    return null;
  } catch (e) {
    return '$e';
  }
}

/// Performs a real OpenAI-compatible streaming (`stream: true`) chat request
/// and collects SSE `delta.content` chunks until `[DONE]`. Never exposes API key.
Future<Map<String, dynamic>> testOpenAiModelConnection(ModelProviderSettings s) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = await client.openUrl('POST', Uri.parse(s.chatUrl));
    req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
    req.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
    if (s.apiKey.trim().isNotEmpty) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${s.apiKey.trim()}');
    }
    req.add(utf8.encode(jsonEncode({
      'model': s.model.trim(),
      'messages': [
        {'role': 'user', 'content': '请只回复两个字：正常'},
      ],
      'max_tokens': 32,
      'temperature': 0.0,
      'stream': true,
    })));
    final resp = await req.close().timeout(Duration(seconds: s.timeoutSecs.clamp(5, 900)));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      final text = await resp.transform(utf8.decoder).join();
      var snippet = text.length > 240 ? text.substring(0, 240) : text;
      if (s.apiKey.trim().isNotEmpty) snippet = snippet.replaceAll(s.apiKey.trim(), '***');
      return {'ok': false, 'status': resp.statusCode, 'message': 'HTTP ${resp.statusCode}：$snippet'};
    }
    final sb = StringBuffer();
    final buf = <int>[];
    var done = false;
    final timeout = Duration(seconds: s.timeoutSecs.clamp(5, 900));
    await for (final chunk in resp.timeout(timeout)) {
      buf.addAll(chunk);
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
    }
    final text = sb.toString().trim();
    return {
      'ok': text.isNotEmpty,
      'status': resp.statusCode,
      'message': text.isEmpty ? '流式接口未返回正文' : text,
    };
  } catch (e) {
    return {'ok': false, 'status': 0, 'message': '流式连接异常：$e'};
  } finally {
    client.close(force: true);
  }
}
