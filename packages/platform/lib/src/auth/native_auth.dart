import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../host_data.dart';
import '../private_store.dart';
import 'supabase.dart';

/// Login lives in the client process. No OAuth code or credential crosses the
/// Flutter/Harness command channel.
abstract class NativeAuth {
  Uri get redirect;
  bool get hostRefreshes;
  Future<Json?> read();
  Future<void> save(Json? value);
  Future<Uri> authorize(Uri url);
  Future<Uri> waitForReset() async => throw AuthProblem.unavailable;
  Future<void> cancel();

  bool get supportsApple => false;
  Future<void> cancelApple() => cancel();

  Future<String> appleIdentityToken(String nonce) async {
    if (!supportsApple) throw AuthProblem.unavailable;
    try {
      final token = await ChannelAuth.channel.invokeMethod<String>(
        'signInApple',
        nonce,
      );
      if (token == null || token.isEmpty) throw AuthProblem.invalid;
      return token;
    } on PlatformException catch (error) {
      if (error.code == 'missing_entitlement') {
        throw AuthProblem.appleSigning;
      }
      throw error.code == 'cancelled'
          ? AuthProblem.cancelled
          : AuthProblem.denied;
    } on MissingPluginException {
      throw AuthProblem.unavailable;
    }
  }

  // Only a newly accepted interactive login may request foreground focus.
  Future<void> signInCompleted() async {}

  // Only mobile needs to resume a browser round trip after process death.
  Future<void> remember(Json? value) async {}
  Future<({Json pending, Uri callback})?> recover() async => null;
  void dispose() {}
}

class DesktopAuth extends NativeAuth {
  DesktopAuth({
    this.directory,
    Future<void> Function(Uri)? launch,
    int port = 53682,
  }) : _macos = false,
       _browser = _LoopbackBrowser(launch ?? _launch, port: port);

  DesktopAuth.macos({this.directory, int port = 53682})
    : _macos = true,
      _browser = _LoopbackBrowser(ChannelAuth._launch, port: port);

  final bool _macos;

  @override
  bool get supportsApple => _macos;

  @override
  Future<void> cancelApple() async {
    if (_macos) await ChannelAuth.channel.invokeMethod<void>('cancelApple');
  }

  @override
  Future<void> signInCompleted() async {
    if (_macos) await ChannelAuth.channel.invokeMethod<void>('activate');
  }

  final Directory? directory;
  final _LoopbackBrowser _browser;
  @override
  Uri get redirect => _browser.redirect;
  @override
  bool get hostRefreshes => true;

  Directory get _root =>
      directory ??
      Directory(resolveHostDataDir() ?? (throw AuthProblem.storage));
  File get _file => File('${_root.path}/supabase-account.json');

  @override
  Future<Json?> read() async {
    if (Platform.isMacOS && directory == null) {
      try {
        return await privateStore('read_session');
      } catch (_) {
        throw AuthProblem.storage;
      }
    }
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
      if (Platform.isMacOS && directory == null) {
        try {
          await privateStore(
            value == null ? 'remove_session' : 'save_session',
            value,
          );
          return;
        } catch (_) {
          throw AuthProblem.storage;
        }
      }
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

  static Future<void> _launch(Uri url) async {
    final process = await Process.start('/usr/bin/xdg-open', [url.toString()]);
    // xdg-open may remain running until the browser closes.
    unawaited(process.stdout.drain<void>());
    unawaited(process.stderr.drain<void>());
    if (await process.exitCode != 0) throw AuthProblem.browser;
  }

  @override
  Future<Uri> authorize(Uri url) => _browser.authorize(url);

  @override
  Future<Uri> waitForReset() => _browser.authorize(null);

  @override
  Future<void> cancel() => _browser.cancel();
}

/// Listen only for this PKCE attempt, on this device. A browser page may
/// wake the Android window but never passes it the code or any credential.
class _LoopbackBrowser {
  _LoopbackBrowser(this.launch, {int port = 53682, this.android = false})
    : redirect = Uri.parse('http://127.0.0.1:$port/auth/callback');

  final Uri redirect;
  final bool android;
  final Future<void> Function(Uri) launch;
  HttpServer? _server;
  Completer<Uri>? _callback;

  Future<Uri> authorize(Uri? url) async {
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
        (request) => _handle(request, pending, reset: url == null),
        onError: (_) {
          if (!pending.isCompleted) pending.completeError(AuthProblem.browser);
        },
      );
      if (url != null) unawaited(_open(url, pending));
      return await pending.future;
    } on SocketException {
      throw AuthProblem.browser;
    } finally {
      if (_callback == pending) await _close();
    }
  }

  Future<void> _open(Uri url, Completer<Uri> pending) async {
    try {
      await launch(url);
    } catch (_) {
      if (!pending.isCompleted) pending.completeError(AuthProblem.browser);
    }
  }

  Future<void> _handle(
    HttpRequest request,
    Completer<Uri> pending, {
    required bool reset,
  }) async {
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
        ..write(valid ? _returnPage(denied, reset) : '未找到此页面。');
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
  String _returnPage(bool denied, bool reset) =>
      '''<!doctype html>
<html lang="zh-CN"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>返回 OnAgents</title>
<style>
body{margin:0;display:grid;min-height:100vh;place-items:center;
background:#f5f8f4;color:#192825;font:16px/1.7 system-ui,sans-serif}
main{padding:2rem}header{font-size:22px;letter-spacing:-.6px;font-weight:700}
b{display:inline-block;text-align:center;vertical-align:middle;
width:34px;height:34px;line-height:34px;margin-right:10px;
background:#183a33;border-radius:9px;color:#ffb35c}
h1{margin:2rem 0 .5rem;font-size:23px;font-size:clamp(23px,5vw,30px)}
p{margin:0;color:#536b61}
a{display:inline-block;margin-top:1.5rem;padding:.7rem 1.3rem;
border-radius:10px;background:#183a33;color:white;text-decoration:none}
</style>
<main><header><b aria-hidden="true">✳</b>OnAgents</header>
<h1>${denied ? (reset ? '重置链接不可用' : 'GitHub 授权未完成') : '已收到授权结果'}</h1>
<p>${reset
          ? '请返回 OnAgents 继续重置密码。'
          : denied
          ? '请返回 OnAgents 重新登录。'
          : '请返回 OnAgents 查看登录状态。'}可以关闭此页面。</p>
${android ? '<a rel="noreferrer" href="dev.looopmax.onagents://auth/callback">返回 OnAgents</a>' : ''}
</main></html>''';

  Future<void> _close() async {
    final server = _server;
    _callback = null;
    _server = null;
    await server?.close(force: true);
  }

  Future<void> cancel() async {
    final pending = _callback;
    if (_server != null && pending != null && !pending.isCompleted) {
      pending.completeError(AuthProblem.cancelled);
    }
    await _close();
  }
}

/// System browser and secure storage are native. Credentials and a PKCE
/// verifier never cross the Harness channel. Android and iOS use app callbacks.
class ChannelAuth extends NativeAuth {
  ChannelAuth.android({
    // Our project allowlists the app URI. Only test projects without this
    // registration need to opt into a device-local browser listener.
    bool loopback = const bool.fromEnvironment('onagents_android_loopback'),
    int port = 53682,
  }) : this._(android: true, loopback: loopback, port: port);

  ChannelAuth.ios() : this._(safari: true, loopback: false);

  ChannelAuth.windows({int port = 53682}) : this._(port: port);

  ChannelAuth.ohos({int port = 53682}) : this._(port: port);

  ChannelAuth._({
    bool android = false,
    bool safari = false,
    bool loopback = true,
    int port = 53682,
  }) : _appLinks = android || safari,
       _safari = safari,
       _browser = loopback
           ? _LoopbackBrowser(_launch, android: android, port: port)
           : null {
    _channelOwner = this;
    channel.setMethodCallHandler((call) async {
      if (_appLinks && call.method == 'callbackReady') await _deliver();
      if (_safari && call.method == 'browserClosed') _cancelCallback();
    });
  }

  final bool _appLinks;
  final bool _safari;

  @override
  bool get supportsApple => _safari;

  void Function()? onRecoveryReady;
  // A replaced login can finish disposing after its successor registers.
  static ChannelAuth? _channelOwner;
  static const channel = MethodChannel('dev.looopmax.onagents/github.v1');
  static final _appUri = Uri.parse('dev.looopmax.onagents://auth/callback');
  final _LoopbackBrowser? _browser;
  Completer<Uri>? _callback;

  @override
  Uri get redirect => _browser?.redirect ?? _appUri;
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
  Future<void> remember(Json? value) async {
    // A loopback socket cannot survive process death. Keep its verifier in
    // memory only, and discard pending app links left from an earlier build.
    if (_appLinks && (_browser == null || value == null)) {
      await _save('pending', value);
    }
  }

  Future<Uri?> _take() async {
    final value = await channel.invokeMethod<String>('takeCallback');
    return value == null ? null : Uri.tryParse(value);
  }

  @override
  Future<({Json pending, Uri callback})?> recover() async {
    if (!_appLinks) return null;
    final callback = await _take();
    final pending = await _read('pending');
    if (pending == null) return null;
    // A user may reopen the app manually before completing external OAuth.
    final created = pending['created'];
    if ((_safari || pending['resetEmail'] != null) &&
        callback == null &&
        created is int &&
        created <= unixTime &&
        unixTime - created <= 300) {
      return null;
    }
    await remember(null);
    return _browser != null || callback == null
        ? null
        : (pending: pending, callback: callback);
  }

  static Future<void> _launch(Uri url) =>
      channel.invokeMethod<void>('open', url.toString());

  @override
  Future<Uri> waitForReset() => _listen(null);

  @override
  Future<Uri> authorize(Uri url) => _listen(url);

  Future<Uri> _listen(Uri? url) async {
    final browser = _browser;
    if (browser != null) return browser.authorize(url);
    final pending = _callback = Completer<Uri>();
    try {
      if (url == null) return await pending.future;
      // Listen for cancellation even while the system is opening the browser.
      unawaited(
        _launch(url).catchError((Object _) {
          if (!pending.isCompleted) pending.completeError(AuthProblem.browser);
        }),
      );
      return await pending.future;
    } finally {
      if (_callback == pending) _callback = null;
    }
  }

  Future<void> _deliver() async {
    final pending = _callback;
    if (pending == null && _safari) {
      onRecoveryReady?.call();
      return;
    }
    if (pending == null || pending.isCompleted) return;
    final uri = await _take();
    if (uri != null && !pending.isCompleted) pending.complete(uri);
  }

  @override
  Future<void> cancel() async {
    await _browser?.cancel();
    if (_safari && (_channelOwner == null || identical(_channelOwner, this))) {
      await channel.invokeMethod<void>('closeBrowser');
    }
    _cancelCallback();
  }

  void _cancelCallback() {
    final pending = _callback;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(AuthProblem.cancelled);
    }
  }

  @override
  void dispose() {
    if (identical(_channelOwner, this)) {
      onRecoveryReady = null;
      _channelOwner = null;
      channel.setMethodCallHandler(null);
    }
    unawaited(_browser?.cancel());
  }
}
