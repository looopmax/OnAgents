import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';

/// Overridable holder so widget tests never start real network checks.
class AppUpdates {
  AppUpdates._();

  static UpdateLifecycle? overrideInstance;

  static UpdateLifecycle? get instance => overrideInstance;
}

/// Owns the app-wide update service, timers and host-stop coordination.
class UpdateLifecycle with WidgetsBindingObserver {
  UpdateLifecycle._(this.service);

  final UpdateService service;
  Timer? _checkTimer;
  Timer? _hotConfigTimer;
  bool _started = false;
  LocalSession? _session;

  static Future<UpdateLifecycle?> start({LocalSession? session}) async {
    if (kIsWeb) return null;
    try {
      final service = await createDefaultUpdateService();
      if (service == null) return null;
      await service.initialize();
      final lifecycle = UpdateLifecycle._(service).._session = session;
      lifecycle._start();
      return lifecycle;
    } catch (_) {
      return null;
    }
  }

  void _start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    // First check after startup settles; silent when not manual.
    Timer(const Duration(seconds: 15), () {
      if (service.autoCheck) unawaited(service.check());
      unawaited(service.refreshHotConfig());
    });
    _checkTimer = Timer.periodic(const Duration(hours: 4), (_) {
      if (service.autoCheck) unawaited(service.check());
    });
    _hotConfigTimer = Timer.periodic(const Duration(minutes: 30), (_) {
      unawaited(service.refreshHotConfig());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(service.refreshHotConfig());
      if (service.autoCheck) unawaited(service.check());
    }
  }

  Future<bool> installNow({Future<void> Function()? flushDraft}) {
    final session = _session;
    return service.installNow(
      flushDraft: flushDraft,
      stopHost: session == null ? null : () => _stopHostSafely(session),
    );
  }

  Future<bool> _stopHostSafely(LocalSession session) async {
    if (!session.online || session.view == null) return true;
    try {
      await session.submit(
        Operation.STOP_HOST,
        expectedActivity: session.view!.activityId,
      );
    } catch (_) {
      // The external updater still verifies singleton locks before replacing.
    }
    final deadline = DateTime.now().add(const Duration(seconds: 8));
    while (DateTime.now().isBefore(deadline)) {
      if (!session.online) return true;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return !session.online;
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _checkTimer?.cancel();
    _hotConfigTimer?.cancel();
  }
}
