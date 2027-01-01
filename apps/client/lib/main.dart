import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'appearance.dart';
import 'auth/login_page.dart';
import 'settings/update_lifecycle.dart';
import 'workspace/workspace_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await appAppearance.load();
  runApp(OnAgents(transport: applicationTransport()));
}

class OnAgents extends StatelessWidget {
  const OnAgents({super.key, required this.transport, this.auth});

  final LocalTransport? transport;
  final GitHubAuth? auth;

  @override
  Widget build(BuildContext context) {
    final link = transport;
    return link == null
        ? _app(const _Unavailable())
        : _Client(key: ObjectKey(link), transport: link, auth: auth);
  }
}

// A logout also discards the entire authenticated Navigator and its dialogs.
Widget _app(Widget home, {bool signedIn = false}) => ListenableBuilder(
  listenable: appAppearance,
  builder: (context, _) => MaterialApp(
    key: ValueKey(signedIn),
    debugShowCheckedModeBanner: false,
    title: 'OnAgents',
    theme: buildTheme(),
    darkTheme: buildTheme(dark: true),
    themeMode: appAppearance.mode,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    builder: (context, child) {
      setDesignDarkMode(Theme.of(context).brightness == Brightness.dark);
      return child!;
    },
    home: home,
  ),
);

class _Client extends StatefulWidget {
  const _Client({super.key, required this.transport, this.auth});
  final LocalTransport transport;
  final GitHubAuth? auth;

  @override
  State<_Client> createState() => _ClientState();
}

class _ClientState extends State<_Client> with WidgetsBindingObserver {
  late final LocalSession session;
  late final GitHubAuth auth;
  late final StreamSubscription<AuthProblem> invalidations;
  LoginPhase phase = LoginPhase.restoring;
  bool _recoveryQueued = false;
  bool _appleLogin = false;
  AuthProblem? problem;
  UpdateLifecycle? _updates;
  bool _ownsUpdates = false;

  @override
  void initState() {
    super.initState();
    auth = widget.auth ?? GitHubAuth(widget.transport);
    if (auth case final GitHubLogin login) {
      login.onRecoveryReady = () {
        if (!mounted) return;
        if (phase == LoginPhase.restoring) {
          _recoveryQueued = true;
        } else if (phase == LoginPhase.ready) {
          unawaited(_login(restore: true));
        }
      };
    }
    session = LocalSession(
      widget.transport,
      requireDeviceOnly: true,
      authorizeLaunch: Platform.isMacOS && widget.auth == null
          ? _authorizeLaunch
          : null,
    );
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    Future<void>? probe;
    if (session.embedded &&
        (lifecycle == AppLifecycleState.paused ||
            lifecycle == AppLifecycleState.hidden)) {
      session.pause();
    } else {
      // connect() probes first and launches the adjacent Host only if absent.
      probe = session.connect();
    }
    invalidations = auth.invalidations.listen(_failed);
    if (AppUpdates.overrideInstance case final preset?) {
      _updates = preset;
    } else {
      unawaited(
        UpdateLifecycle.start(session: session).then((lifecycle) {
          if (lifecycle != null && !_disposedLifecycle) {
            _updates = lifecycle;
            _ownsUpdates = true;
            AppUpdates.overrideInstance = lifecycle;
          } else {
            lifecycle?.dispose();
          }
        }),
      );
    }
    // A pre-upgrade desktop process can still publish tasks. Probe before
    // making a new credential available to that process.
    if (probe != null && !session.embedded) {
      unawaited(
        probe.then((_) async {
          if (mounted) await _login(restore: true);
        }),
      );
    } else {
      unawaited(_login(restore: true));
    }
  }

  Future<bool> _authorizeLaunch() async {
    // Do not show a Keychain request from a hidden login item.
    final binding = WidgetsBinding.instance;
    await binding.endOfFrame;
    if (!mounted || binding.lifecycleState != AppLifecycleState.resumed) {
      return false;
    }
    return requestHostKeychainAccess();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        session.pause();
      case AppLifecycleState.inactive:
      case AppLifecycleState.resumed:
        unawaited(session.resume());
        if (state == AppLifecycleState.resumed) auth.resume();
    }
  }

  void _failed(Object error) {
    if (!mounted) return;
    setState(() {
      problem = error is AuthProblem ? error : AuthProblem.unavailable;
      phase = error == AuthProblem.cleanup
          ? LoginPhase.signOutFailed
          : LoginPhase.ready;
    });
  }

  Future<void> _login({bool restore = false, bool apple = false}) async {
    if (!session.embedded && !session.online) {
      setState(() {
        phase = LoginPhase.ready;
        problem = null;
      });
      return;
    }
    setState(() {
      problem = null;
      _appleLogin = apple;
      phase = restore ? LoginPhase.restoring : LoginPhase.authorizing;
    });
    try {
      final bool signedIn;
      if (restore) {
        signedIn = await auth.restore();
      } else {
        if (apple) {
          await (auth as AppleAuth).signInApple();
        } else {
          await auth.signIn();
        }
        signedIn = true;
      }
      if (!mounted) return;
      setState(() {
        phase = signedIn && auth.account != null
            ? LoginPhase.signedIn
            : LoginPhase.ready;
      });
    } catch (error) {
      _failed(error);
    } finally {
      if (restore && _recoveryQueued) {
        _recoveryQueued = false;
        if (mounted && phase == LoginPhase.ready) {
          unawaited(_login(restore: true));
        }
      }
    }
  }

  Future<bool> _email(
    String email,
    String password, {
    required bool register,
  }) async {
    try {
      final signedIn = await (auth as EmailAuth).signInEmail(
        email,
        password,
        register: register,
      );
      if (mounted && signedIn && auth.account != null) {
        setState(() {
          problem = null;
          phase = LoginPhase.signedIn;
        });
      }
      return signedIn;
    } on AuthProblem catch (error) {
      if (error == AuthProblem.cleanup) _failed(error);
      rethrow;
    }
  }

  Future<void> _signOut() async {
    setState(() {
      problem = null;
      phase = LoginPhase.signingOut;
    });
    try {
      await auth.signOut();
      if (mounted) setState(() => phase = LoginPhase.ready);
    } catch (_) {
      // Keep private routes closed without implying local logout succeeded.
      if (mounted) setState(() => phase = LoginPhase.signOutFailed);
    }
  }

  bool _disposedLifecycle = false;

  @override
  void dispose() {
    _disposedLifecycle = true;
    if (_ownsUpdates) {
      _updates?.dispose();
      if (identical(AppUpdates.overrideInstance, _updates)) {
        AppUpdates.overrideInstance = null;
      }
    }
    WidgetsBinding.instance.removeObserver(this);
    unawaited(invalidations.cancel());
    auth.dispose();
    session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (phase == LoginPhase.signedIn && auth.account != null) {
      return _app(
        WorkspacePage(
          session: session,
          account: auth.account!,
          directory: auth is GitHubLogin ? (auth as GitHubLogin).devices : null,
          auth: auth,
          onSignOut: _signOut,
        ),
        signedIn: true,
      );
    }
    return _app(
      LoginPage(
        session: session,
        phase: phase,
        problem: problem,
        onLogin: _login,
        appleLogin: _appleLogin,
        onApple: auth is AppleAuth && (auth as AppleAuth).supportsApple
            ? () => _login(apple: true)
            : null,
        requestAccess: Platform.isMacOS && auth is GitHubLogin
            ? requestHostKeychainAccess
            : null,
        onEmail: auth is EmailAuth ? _email : null,
        recovery: auth is EmailRecoveryAuth ? auth as EmailRecoveryAuth : null,
        onCancel: () => auth.cancel().catchError(_failed),
        onRetry: phase == LoginPhase.signOutFailed
            ? _signOut
            : () => _login(restore: true),
      ),
    );
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable();

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: paper,
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 370),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Brand(size: 52),
                const SizedBox(height: 22),
                Text('本机服务不可用', style: type(22, weight: FontWeight.w600)),
                const SizedBox(height: 10),
                Text(
                  '请在 Mac 上使用包含本机服务的完整应用，或用 iPhone、iPad 连接已登录的 Mac。',
                  textAlign: TextAlign.center,
                  style: type(14, color: subtle, height: 1.6),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
