import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'package:onagents_client_sdk/onagents_client_sdk.dart'
    show LocalTransport;

import '../../account_link.dart';
import 'native_auth.dart';
import 'supabase.dart';

part 'device_directory.dart';

abstract interface class GitHubAuth {
  factory GitHubAuth([LocalTransport? transport]) => GitHubLogin(
    platform: switch (Platform.operatingSystem) {
      'android' => ChannelAuth.android(),
      'ios' => ChannelAuth.ios(),
      'ohos' => ChannelAuth.ohos(),
      'windows' => ChannelAuth.windows(),
      'macos' => DesktopAuth.macos(),
      _ => DesktopAuth(),
    },
    controller: transport is AccountTransport ? transport : null,
  );

  Stream<AuthProblem> get invalidations;
  GitHubAccount? get account;
  Future<bool> restore();
  Future<void> signIn();
  Future<void> cancel();
  Future<void> signOut();
  void resume();
  void dispose();
}

abstract interface class AppleAuth {
  bool get supportsApple;
  Future<void> signInApple();
}

abstract interface class EmailRecoveryAuth {
  String? get resetEmail;
  Future<void> requestPasswordReset(String email, void Function() onSent);
  Future<void> resetPassword(String password);
  Future<void> cancelPasswordReset();
}

abstract interface class EmailPasswordAuth {
  String? get passwordEmail;
  Future<void> setEmailPassword(String password);
}

abstract interface class EmailAuth {
  /// Returns false if registration succeeded but requires email confirmation.
  Future<bool> signInEmail(
    String email,
    String password, {
    required bool register,
  });
}

// Cancellation can interrupt browser/network waits. Once a write has started
// its owner must finish or roll it back before another attempt can start.
class _SignInAttempt {
  final cancelled = Completer<void>();
  final finished = Completer<void>();
  Future<AuthSession?>? exchange;

  Future<T> waitFor<T>(Future<T> operation) => Future.any<T>([
    operation,
    cancelled.future.then<T>((_) => throw AuthProblem.cancelled),
  ]);
}

/// One browser attempt, one refresh owner. Desktop AccountSync rotates tokens
/// even while the UI is closed. Only the mobile client rotates its own tokens.
class GitHubLogin
    implements
        GitHubAuth,
        EmailAuth,
        AppleAuth,
        EmailPasswordAuth,
        EmailRecoveryAuth {
  late final DeviceDirectory devices = _Devices(this);
  GitHubLogin({
    required this.platform,
    this.controller,
    this.loadProject = AuthProject.load,
    http.Client? client,
    this.timeout = const Duration(minutes: 5),
  }) : _client = client ?? http.Client();

  final NativeAuth platform;
  set onRecoveryReady(void Function() callback) {
    final native = platform;
    if (native is ChannelAuth) native.onRecoveryReady = callback;
  }

  final AccountTransport? controller;
  final Future<AuthProject> Function() loadProject;
  final Duration timeout;
  final http.Client _client;
  final _events = StreamController<AuthProblem>.broadcast();
  @override
  Stream<AuthProblem> get invalidations => _events.stream;
  @override
  GitHubAccount? get account => _session?.profile;

  int _epoch = 0;
  bool _busy = false;
  SupabaseAuth? _api;
  AuthSession? _session;
  // Never publish recovery grants to the Host, disk or normal login state.
  ({SupabaseAuth api, AuthSession session})? _reset;
  _SignInAttempt? _resetAttempt;

  Timer? _timer;
  Future<void>? _writing;
  _SignInAttempt? _attempt;

  void _check(int epoch) {
    if (_epoch != epoch) throw AuthProblem.cancelled;
  }

  Future<void> _store(
    AuthSession value,
    int epoch, [
    _SignInAttempt? attempt,
  ]) async {
    _check(epoch);
    final writing = _writing = platform.save(value.forDisk(_api!.project));
    try {
      await writing;
      if (attempt?.cancelled.isCompleted == true) {
        try {
          await platform.save(null);
        } catch (_) {
          throw AuthProblem.cleanup;
        }
        throw AuthProblem.cancelled;
      }
      // Publish in the same turn as the final cancellation check.
      _accept(value, epoch);
    } finally {
      if (identical(_writing, writing)) _writing = null;
    }
  }

  void _accept(AuthSession session, int epoch) {
    _check(epoch);
    _session = session;
    final project = _api!.project;
    controller?.bindAccount(
      owner: session.id,
      url: project.origin.origin,
      publishable: project.key,
      access: () {
        final current = _session;
        if (_epoch != epoch ||
            current == null ||
            current.id != session.id ||
            current.expires <= unixTime) {
          return null;
        }
        return current.access;
      },
    );
    _timer?.cancel();
    final early = platform.hostRefreshes ? 0 : 60;
    final seconds = (session.expires - unixTime - early).clamp(1, 300);
    _timer = Timer(Duration(seconds: seconds), resume);
  }

  @override
  Future<bool> restore() async {
    if (_busy) throw AuthProblem.cancelled;
    _busy = true;
    final epoch = ++_epoch;
    try {
      final recovery = await platform.recover();
      final stored = await platform.read();
      if (recovery == null &&
          !LoginProvider.values.any((p) => p.name == stored?['provider'])) {
        return false;
      }
      final api = _api = SupabaseAuth(await loadProject(), _client);
      _check(epoch);
      if (recovery != null) {
        final pending = recovery.pending;
        final created = pending['created'];
        final verifier = pending['verifier'];
        if (pending['origin'] != api.project.origin.origin ||
            created is! int ||
            created > unixTime ||
            unixTime - created > timeout.inSeconds ||
            verifier is! String ||
            !RegExp(r'^[A-Za-z0-9_-]{64}$').hasMatch(verifier)) {
          throw AuthProblem.expired;
        }
        if (pending.containsKey('resetEmail')) {
          if (stored != null || pending['resetEmail'] is! String) {
            throw AuthProblem.invalid;
          }
          await _acceptReset(
            api,
            pending['resetEmail'] as String,
            recovery.callback,
            verifier,
            epoch,
          );
          return false;
        }
        final session = await api.exchange(
          platform.redirect,
          recovery.callback,
          verifier,
        );
        try {
          await _store(session, epoch);
        } catch (_) {
          unawaited(_revoke(api, session));
          rethrow;
        }
      } else {
        final session = AuthSession.fromDisk(stored!, api.project);
        await _validate(session, epoch);
      }
      return true;
    } on AuthProblem {
      rethrow;
    } catch (_) {
      throw AuthProblem.storage;
    } finally {
      _busy = false;
    }
  }

  @override
  Future<void> signIn() async {
    await _signIn(_authorize);
  }

  @override
  bool get supportsApple => platform.supportsApple;

  @override
  Future<void> signInApple() async {
    if (!supportsApple) throw AuthProblem.unavailable;
    await _signIn((api, epoch, attempt) async {
      final nonce = newVerifier();
      final String token;
      try {
        token = await attempt.waitFor(
          platform.appleIdentityToken(nonce).timeout(timeout),
        );
      } finally {
        try {
          await platform.cancelApple();
        } catch (_) {
          // Native teardown must not mask the original authorization result.
        }
      }
      _check(epoch);
      final exchange = api.apple(token, nonce);
      attempt.exchange = exchange;
      return attempt.waitFor(exchange);
    });
  }

  @override
  String? get resetEmail => _reset?.session.profile?.verifiedEmail;

  Future<void> _acceptReset(
    SupabaseAuth api,
    String email,
    Uri callback,
    String verifier,
    int epoch,
  ) async {
    AuthSession? issued;
    try {
      issued = await api.exchange(
        platform.redirect,
        callback,
        verifier,
        provider: LoginProvider.email,
      );
      _check(epoch);
      if (issued.profile?.verifiedEmail?.toLowerCase() != email.toLowerCase()) {
        throw AuthProblem.denied;
      }
      _reset = (api: api, session: issued);
    } on AuthProblem catch (e) {
      if (issued != null) unawaited(_revoke(api, issued));
      if (e == AuthProblem.invalid || e == AuthProblem.denied) {
        throw AuthProblem.expired;
      }
      rethrow;
    }
  }

  @override
  Future<void> requestPasswordReset(
    String email,
    void Function() onSent,
  ) async {
    if (_busy || _session != null || _reset != null) {
      throw AuthProblem.cancelled;
    }
    _busy = true;
    final epoch = ++_epoch;
    final attempt = _resetAttempt = _attempt = _SignInAttempt();
    try {
      final api = _api = SupabaseAuth(await loadProject(), _client);
      _check(epoch);
      final verifier = newVerifier();
      await platform.remember({
        'origin': api.project.origin.origin,
        'created': unixTime,
        'verifier': verifier,
        'resetEmail': email,
      });
      _check(epoch);
      // Listen before sending so the link can be opened immediately.
      final callback = platform.waitForReset();
      Future<void> send() async {
        await api.requestReset(email, platform.redirect, verifier);
        if (_epoch == epoch) onSent();
      }

      await attempt.waitFor(
        Future.wait<void>([
          callback,
          send(),
        ], eagerError: true).timeout(timeout),
      );
      _check(epoch);
      await _acceptReset(api, email, await callback, verifier, epoch);
    } on TimeoutException {
      throw AuthProblem.expired;
    } finally {
      try {
        await platform.cancel();
      } finally {
        try {
          await platform.remember(null);
        } finally {
          _busy = false;
          _attempt = _resetAttempt = null;
          attempt.finished.complete();
        }
      }
    }
  }

  @override
  Future<void> resetPassword(String password) async {
    final grant = _reset;
    if (grant == null || grant.session.expires <= unixTime) {
      throw AuthProblem.expired;
    }
    if (password.length < 6) throw AuthProblem.registrationFailed;
    await grant.api.setPassword(grant.session, password);
    _discardReset();
  }

  void _discardReset() {
    final grant = _reset;
    _reset = null;
    if (grant != null) unawaited(_revoke(grant.api, grant.session));
  }

  @override
  Future<void> cancelPasswordReset() async {
    if (_resetAttempt != null) await cancel();
    _discardReset();
  }

  @override
  String? get passwordEmail => account?.verifiedEmail;

  @override
  Future<void> setEmailPassword(String password) async {
    final session = _session;
    if (session == null || session.expires <= unixTime) {
      throw AuthProblem.expired;
    }
    if (passwordEmail == null) throw AuthProblem.emailUnconfirmed;
    if (password.length < 6) throw AuthProblem.registrationFailed;
    final epoch = _epoch;
    await _api!.setPassword(session, password);
    _check(epoch);
  }

  @override
  Future<bool> signInEmail(
    String email,
    String password, {
    required bool register,
  }) => _signIn((api, epoch, attempt) {
    final exchange = api.email(email, password, register: register);
    attempt.exchange = exchange;
    return attempt.waitFor(exchange);
  });

  Future<bool> _signIn(
    Future<AuthSession?> Function(SupabaseAuth, int, _SignInAttempt) authorize,
  ) async {
    if (_busy || _session != null) throw AuthProblem.cancelled;
    _discardReset();
    _busy = true;
    final epoch = ++_epoch;
    final attempt = _attempt = _SignInAttempt();
    try {
      final api = _api = SupabaseAuth(await loadProject(), _client);
      _check(epoch);
      try {
        final session = await authorize(api, epoch, attempt);
        _check(epoch);
        if (session == null) return false;
        await _store(session, epoch, attempt);
      } catch (error) {
        // The server can issue a session even after cancellation. Keep the
        // original exchange and project so a retry can never be signed out.
        final exchange = attempt.exchange;
        if (exchange != null) {
          final revoke = _revoke(api, exchange);
          if (error == AuthProblem.cleanup) {
            // Local rollback failed, so the stored token might still be usable.
            await revoke;
          } else {
            unawaited(revoke);
          }
        }
        rethrow;
      }
      // Window activation is best effort. A missing native handler must
      // never revoke a session that has already been committed.
      if (_epoch == epoch && _session != null) {
        try {
          await platform.signInCompleted();
        } catch (_) {
          // The user can still return to the signed-in window manually.
        }
      }
      return true;
    } on TimeoutException {
      throw AuthProblem.timeout;
    } on AuthProblem {
      rethrow;
    } catch (_) {
      throw AuthProblem.storage;
    } finally {
      _busy = false;
      _attempt = null;
      attempt.finished.complete();
    }
  }

  // Clean up the one-use verifier before publishing or persisting a session.
  // Otherwise a failed cleanup would show the login page with a live account.
  Future<AuthSession> _authorize(
    SupabaseAuth api,
    int epoch,
    _SignInAttempt attempt,
  ) async {
    final verifier = newVerifier();
    try {
      await platform.remember({
        'origin': api.project.origin.origin,
        'verifier': verifier,
        'created': unixTime,
      });
      _check(epoch);
      final uri = await attempt.waitFor(
        platform
            .authorize(api.authorization(platform.redirect, verifier))
            .timeout(timeout),
      );
      _check(epoch);
      final exchange = api.exchange(platform.redirect, uri, verifier);
      attempt.exchange = exchange;
      return await attempt.waitFor(exchange);
    } finally {
      try {
        await platform.cancel();
      } finally {
        await platform.remember(null);
      }
    }
  }

  @override
  Future<void> cancel() async {
    final attempt = _attempt;
    if (attempt == null || _session != null) return;
    if (!attempt.cancelled.isCompleted) {
      _epoch++;
      attempt.cancelled.complete();
    }
    await attempt.finished.future;
  }

  Future<void> _validate(AuthSession session, int epoch) async {
    final api = _api!;
    if (platform.hostRefreshes) {
      // Give the separate Host time to start and rotate an expired session.
      for (var n = 0; session.expires <= unixTime && n < 20; n++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        _check(epoch);
        final current = await platform.read();
        if (current == null) throw AuthProblem.expired;
        final next = AuthSession.fromDisk(current, api.project);
        if (next.id != session.id || next.provider != session.provider) {
          throw AuthProblem.denied;
        }
        session = next;
      }
      if (session.expires <= unixTime) throw AuthProblem.expired;
    } else if (session.expires <= unixTime + 60) {
      session = await api.refresh(session);
      await _store(session, epoch);
      return;
    }
    await api.verify(session);
    _accept(session, epoch);
  }

  @override
  void resume() {
    if (!_busy && _session != null) unawaited(_renew(_epoch));
  }

  Future<void> _renew(int epoch) async {
    _busy = true;
    try {
      final stored = await platform.read();
      _check(epoch);
      if (stored == null) throw AuthProblem.expired;
      final session = AuthSession.fromDisk(stored, _api!.project);
      if (session.id != _session!.id ||
          session.provider != _session!.provider) {
        throw AuthProblem.denied;
      }
      await _validate(session, epoch);
    } catch (error) {
      if (_epoch != epoch) return;
      _timer?.cancel();
      if (error == AuthProblem.network && _session!.expires > unixTime) {
        final retry = (_session!.expires - unixTime).clamp(1, 30);
        _timer = Timer(Duration(seconds: retry), resume);
        return;
      }
      _session = null;
      await controller?.unbindAccount();
      if (_epoch != epoch) return;
      _events.add(error is AuthProblem ? error : AuthProblem.storage);
    } finally {
      _busy = false;
    }
  }

  @override
  Future<void> signOut() async {
    _epoch++;
    _timer?.cancel();
    final old = _session;
    final api = _api;
    _session = null;
    await controller?.unbindAccount();
    try {
      await _writing;
    } catch (_) {
      // A failed rotation may leave the previous session on disk. Still
      // attempt removal once the concurrent write has finished.
    }
    try {
      await platform.save(null);
    } catch (_) {
      throw AuthProblem.storage;
    } finally {
      // Revoke this device's session even if local cleanup needs a retry.
      // Being offline must neither block local logout nor hide a disk error.
      if (old != null) await _revoke(api!, old);
    }
  }

  Future<void> _revoke(SupabaseAuth api, FutureOr<AuthSession?> issued) async {
    try {
      final session = await issued;
      if (session != null) await api.logout(session);
    } on AuthProblem {
      // No usable grant, or the network is down. Local cleanup still applies.
    }
  }

  @override
  void dispose() {
    _discardReset();
    _epoch++;
    _timer?.cancel();
    unawaited(cancel());
    unawaited(controller?.unbindAccount());
    platform.dispose();
    _client.close();
    unawaited(_events.close());
  }
}
