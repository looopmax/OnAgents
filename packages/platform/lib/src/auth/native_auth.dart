import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'supabase.dart';

/// Login lives in the client process. No OAuth code or credential crosses the
/// Flutter/Harness command channel.
abstract class NativeAuth {
  Uri get redirect;
  bool get hostRefreshes;
  Future<Json?> read();
  Future<void> save(Json? value);
  Future<Uri> authorize(Uri url);
  Future<void> cancel();

  // Only mobile needs to resume a browser round trip after process death.
  Future<void> remember(Json? value) async {}
  Future<({Json pending, Uri callback})?> recover() async => null;
  void dispose() {}
}

class DesktopAuth extends NativeAuth {
  DesktopAuth({this.directory, this.launch, int port = 53682})
    : redirect = Uri.parse('http://127.0.0.1:$port/auth/callback');

  final Directory? directory;
  final Future<void> Function(Uri)? launch;
  @override
  final Uri redirect;
  @override
  bool get hostRefreshes => true;

  Directory get _root =>
      directory ??
      Directory('${xdgRoot('XDG_DATA_HOME', '.local/share')}/onagents');
  File get _file => File('${_root.path}/supabase-account.json');

  @override
  Future<Json?> read() async {
    final file = _file;
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return null;
    if (type != FileSystemEntityType.file ||
        (await file.stat()).mode & 0x3f != 0) {
      throw AuthProblem.storage;
    }
    final value = jsonDecode(await file.readAsString());
    if (value is! Json) throw AuthProblem.invalid;
    return value;
  }

  Future<void> _permissions(String path, String mode) async {
    final result = await Process.run('/bin/chmod', [mode, path]);
    if (result.exitCode != 0) throw AuthProblem.storage;
  }

  @override
  Future<void> save(Json? value) async {
    final root = _root;
    await root.create(recursive: true);
    if (await FileSystemEntity.type(root.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw AuthProblem.storage;
    }
    await _permissions(root.path, '700');
    // The Rust account worker takes this same POSIX lock just before saving
    // rotated credentials. Each replacement is atomic and private from birth.
    final lock = await File(
      '${root.path}/supabase-account.lock',
    ).open(mode: FileMode.append);
    try {
      await lock.lock(FileLock.blockingExclusive);
      if (value == null) {
        if (await _file.exists()) await _file.delete();
        return;
      }
      final temp = await root.createTemp('.account-');
      try {
        final staging = await File(
          '${temp.path}/session',
        ).create(exclusive: true);
        await _permissions(staging.path, '600');
        await staging.writeAsString(jsonEncode(value), flush: true);
        await staging.rename(_file.path);
      } finally {
        await temp.delete(recursive: true);
      }
    } finally {
      await lock.close();
    }
  }

  HttpServer? _server;
  Completer<Uri>? _callback;

  @override
  Future<Uri> authorize(Uri url) async {
    if (_callback != null) throw AuthProblem.browser;
    final pending = _callback = Completer<Uri>();
    try {
      final server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        redirect.port,
      );
      if (pending != _callback) {
        await server.close(force: true);
        throw AuthProblem.cancelled;
      }
      _server = server;
      server.listen(
        (request) => _handle(request, pending),
        onError: (_) {
          if (!pending.isCompleted) pending.completeError(AuthProblem.browser);
        },
      );
      unawaited(_open(url, pending));
      return await pending.future;
    } on SocketException {
      throw AuthProblem.browser;
    } finally {
      if (_callback == pending) await _close();
    }
  }

  Future<void> _open(Uri url, Completer<Uri> pending) async {
    try {
      if (launch != null) return await launch!(url);
      final process = await Process.start(
        Platform.isMacOS ? '/usr/bin/open' : '/usr/bin/xdg-open',
        [url.toString()],
      );
      // xdg-open may remain running until the browser closes.
      unawaited(process.stdout.drain<void>());
      unawaited(process.stderr.drain<void>());
      if (await process.exitCode != 0) throw AuthProblem.browser;
    } catch (_) {
      if (!pending.isCompleted) pending.completeError(AuthProblem.browser);
    }
  }

  Future<void> _handle(HttpRequest request, Completer<Uri> pending) async {
    final response = request.response;
    try {
      final uri = request.uri;
      final valid =
          !pending.isCompleted &&
          request.method == 'GET' &&
          request.headers.value(HttpHeaders.hostHeader) == redirect.authority &&
          uri.path == redirect.path &&
          !uri.hasAuthority &&
          !uri.hasScheme &&
          (uri.queryParameters.containsKey('code') ||
              uri.queryParameters.containsKey('error') ||
              uri.queryParameters.containsKey('error_code'));
      final denied =
          uri.queryParameters.containsKey('error') ||
          uri.queryParameters.containsKey('error_code');
      response
        ..statusCode = valid ? HttpStatus.ok : HttpStatus.notFound
        ..headers.contentType = valid ? ContentType.html : ContentType.text
        ..headers.set('Cache-Control', 'no-store')
        ..headers.set('Referrer-Policy', 'no-referrer')
        ..headers.set('X-Content-Type-Options', 'nosniff')
        ..headers.set(
          'Content-Security-Policy',
          "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'",
        )
        ..write(valid ? _returnPage(denied) : '未找到此页面。');
      await response.close();
      if (valid && !pending.isCompleted) {
        pending.complete(redirect.replace(query: uri.query));
      }
    } catch (_) {
      // A stray or disconnected request must not destroy the outstanding flow.
      await response.close().catchError((_) {});
    }
  }

  // Only static copy. The browser cannot prove that PKCE exchange and
  // local session persistence have completed, and never echoes the code.
  String _returnPage(bool denied) =>
      '''<!doctype html>
<html lang="zh-CN"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>返回 OnAgents</title>
<style>
body{margin:0;display:grid;min-height:100vh;place-items:center;
background:#f5f8f4;color:#192825;font:16px/1.7 system-ui,sans-serif}
main{padding:2rem}header{font-size:22px;letter-spacing:-.6px;font-weight:700}
b{display:inline-grid;place-items:center;width:34px;height:34px;margin-right:10px;
background:#183a33;border-radius:9px;color:#ffb35c}
h1{margin:2rem 0 .5rem;font-size:clamp(23px,5vw,30px)}
p{margin:0;color:#536b61}
</style>
<main><header><b aria-hidden="true">✳</b>OnAgents</header>
<h1>${denied ? 'GitHub 授权未完成' : '已收到 GitHub 授权结果'}</h1>
<p>${denied ? '请返回 OnAgents 重新登录。' : '请返回 OnAgents 查看登录状态。'}可以关闭此页面。</p>
</main></html>''';

  Future<void> _close() async {
    final server = _server;
    _callback = null;
    _server = null;
    await server?.close(force: true);
  }

  @override
  Future<void> cancel() async {
    final pending = _callback;
    if (_server != null && pending != null && !pending.isCompleted) {
      pending.completeError(AuthProblem.cancelled);
    }
    await _close();
  }
}

class AndroidAuth extends NativeAuth {
  AndroidAuth() {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'callbackReady') await _deliver();
    });
  }
  static const channel = MethodChannel('dev.looopmax.onagents/github.v1');
  Completer<Uri>? _callback;

  @override
  final redirect = Uri.parse('dev.looopmax.onagents://auth/callback');
  @override
  bool get hostRefreshes => false;

  Future<Json?> _read(String name) async {
    final raw = await channel.invokeMethod<String>('read', name);
    if (raw == null) return null;
    return jsonDecode(raw) as Json;
  }

  Future<void> _save(String name, Json? json) => channel.invokeMethod<void>(
    'save',
    {'name': name, 'value': json == null ? null : jsonEncode(json)},
  );

  @override
  Future<Json?> read() => _read('session');
  @override
  Future<void> save(Json? value) => _save('session', value);
  @override
  Future<void> remember(Json? value) => _save('pending', value);

  Future<Uri?> _take() async {
    final value = await channel.invokeMethod<String>('takeCallback');
    return value == null ? null : Uri.tryParse(value);
  }

  @override
  Future<({Json pending, Uri callback})?> recover() async {
    final callback = await _take();
    final pending = await _read('pending');
    if (pending == null) return null;
    await remember(null);
    return callback == null ? null : (pending: pending, callback: callback);
  }

  @override
  Future<Uri> authorize(Uri url) async {
    final pending = _callback = Completer<Uri>();
    try {
      await channel.invokeMethod<void>('open', url.toString());
      return await pending.future;
    } on PlatformException {
      throw AuthProblem.browser;
    } finally {
      if (_callback == pending) _callback = null;
    }
  }

  Future<void> _deliver() async {
    final pending = _callback;
    if (pending == null || pending.isCompleted) return;
    final uri = await _take();
    if (uri != null && !pending.isCompleted) pending.complete(uri);
  }

  @override
  Future<void> cancel() async {
    final pending = _callback;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(AuthProblem.cancelled);
    }
  }

  @override
  void dispose() => channel.setMethodCallHandler(null);
}
