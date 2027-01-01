import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'model_settings.dart';

/// Messages are built locally. Providers can echo credentials in errors.
class ModelCatalogException implements Exception {
  const ModelCatalogException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Lists models without making a chat request or changing the saved provider.
Future<List<String>> fetchProviderModels(ModelProviderSettings s) async {
  final base = Uri.tryParse(s.baseUrl.trim());
  if (base == null ||
      !{'http', 'https'}.contains(base.scheme) ||
      base.host.isEmpty ||
      base.userInfo.isNotEmpty ||
      base.hasQuery ||
      base.hasFragment) {
    throw const ModelCatalogException('请填写有效的 HTTP 或 HTTPS 模型服务地址。');
  }
  final timeout = Duration(seconds: s.timeoutSecs.clamp(5, 30));
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    // Match the Host's /v1 default and custom paths, including a full chat URL.
    final endpoint = Uri.parse(s.chatUrl).resolve('../models');
    return await _request(
      client,
      endpoint,
      s.withProviders(const []),
    ).timeout(timeout);
  } on ModelCatalogException {
    rethrow;
  } on TimeoutException {
    throw const ModelCatalogException('获取模型列表超时，请稍后重试。');
  } on FormatException {
    throw const ModelCatalogException('模型列表格式不兼容，请检查服务地址或手动填写模型。');
  } catch (_) {
    throw const ModelCatalogException('无法连接到模型服务，请检查网络和服务地址。');
  } finally {
    client.close(force: true);
  }
}

Future<List<String>> _request(
  HttpClient client,
  Uri endpoint,
  ModelProviderSettings provider,
) async {
  final key = provider.apiKey.trim();
  final request = await client.getUrl(endpoint);
  request.followRedirects = false;
  request.headers.set(HttpHeaders.acceptHeader, 'application/json');
  if (key.isNotEmpty) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
  }
  final response = await request.close();
  final status = response.statusCode;
  if (status == HttpStatus.tooManyRequests) {
    throw ModelCatalogException(
      modelRateLimitMessage(
        provider,
        endpoint,
        response.headers,
        catalog: true,
      ),
    );
  }
  if (status != HttpStatus.ok) {
    final hint = switch (status) {
      401 || 403 => '请检查 API Key 和模型访问权限。',
      404 || 405 => '请检查服务地址，或手动填写模型。',
      >= 300 && < 400 => '服务要求跳转，请直接填写目标地址。',
      _ => '请检查服务状态或手动填写模型。',
    };
    throw ModelCatalogException('获取模型列表失败（HTTP $status）。$hint');
  }

  // Bound the decompressed stream even when Content-Length is absent.
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in response) {
    if (bytes.length + chunk.length > 4 * 1024 * 1024) {
      throw const ModelCatalogException('模型列表过大，请手动填写模型。');
    }
    bytes.add(chunk);
  }
  final body = jsonDecode(utf8.decode(bytes.takeBytes()));
  if (body is! Map || body['data'] is! List) throw const FormatException();
  final ids = <String>{};
  final invalid = RegExp(r'[\x00-\x1f\x7f]');
  for (final row in body['data'] as List) {
    if (row is! Map || row['id'] is! String) continue;
    final id = (row['id'] as String).trim();
    if (id.isEmpty || id.length > 512 || invalid.hasMatch(id) || id == key) {
      continue;
    }
    ids.add(id);
  }
  if (ids.isEmpty) {
    throw const ModelCatalogException('未获取到可用的模型 ID，请检查权限或手动填写模型。');
  }
  return ids.toList()..sort();
}
