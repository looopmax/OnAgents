import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum SystemNotificationAuthorization {
  notDetermined,
  denied,
  allowed,
  unsupported,
}

@immutable
class SystemNotificationSnapshot {
  const SystemNotificationSnapshot({
    required this.authorization,
    required this.enabled,
    required this.mutedThreads,
  });

  const SystemNotificationSnapshot.unsupported()
    : authorization = SystemNotificationAuthorization.unsupported,
      enabled = false,
      mutedThreads = const {};

  final SystemNotificationAuthorization authorization;
  final bool enabled;
  final Set<String> mutedThreads;

  bool get canNotify =>
      enabled && authorization == SystemNotificationAuthorization.allowed;

  bool isMuted(String thread) => mutedThreads.contains(thread);

  factory SystemNotificationSnapshot.fromMap(Map<Object?, Object?> map) {
    final authorization = switch (map['authorization']) {
      'notDetermined' => SystemNotificationAuthorization.notDetermined,
      'denied' => SystemNotificationAuthorization.denied,
      'allowed' => SystemNotificationAuthorization.allowed,
      _ => SystemNotificationAuthorization.unsupported,
    };
    return SystemNotificationSnapshot(
      authorization: authorization,
      enabled: map['enabled'] == true,
      mutedThreads: {
        for (final value in map['mutedThreads'] as List<Object?>? ?? const [])
          if (value is String && value.isNotEmpty) value,
      },
    );
  }
}

/// Device-local system notification preferences and delivery for shared chats.
/// The native side owns UserDefaults and always emits fixed, privacy-safe copy.
class SystemNotifications extends ChangeNotifier {
  SystemNotifications({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(_channelName);

  static const _channelName = 'dev.looopmax.onagents/notifications.v1';
  static final instance = SystemNotifications();
  final MethodChannel _channel;
  final _delivered = <String>{};
  SystemNotificationSnapshot snapshot =
      const SystemNotificationSnapshot.unsupported();
  bool loading = false;

  Future<SystemNotificationSnapshot> refresh() async {
    loading = true;
    try {
      final result = await _channel.invokeMapMethod<Object?, Object?>('state');
      snapshot = result == null
          ? const SystemNotificationSnapshot.unsupported()
          : SystemNotificationSnapshot.fromMap(result);
    } on MissingPluginException {
      snapshot = const SystemNotificationSnapshot.unsupported();
    } on PlatformException {
      snapshot = const SystemNotificationSnapshot.unsupported();
    } finally {
      loading = false;
      notifyListeners();
    }
    return snapshot;
  }

  Future<SystemNotificationSnapshot> requestPermission() async {
    try {
      final result = await _channel.invokeMapMethod<Object?, Object?>(
        'requestPermission',
      );
      if (result != null) snapshot = SystemNotificationSnapshot.fromMap(result);
    } on MissingPluginException {
      snapshot = const SystemNotificationSnapshot.unsupported();
    } on PlatformException {
      snapshot = const SystemNotificationSnapshot.unsupported();
    }
    notifyListeners();
    return snapshot;
  }

  Future<bool> setEnabled(bool enabled) async {
    if (enabled &&
        snapshot.authorization ==
            SystemNotificationAuthorization.notDetermined) {
      final requested = await requestPermission();
      if (requested.authorization != SystemNotificationAuthorization.allowed) {
        return false;
      }
    }
    if (enabled &&
        snapshot.authorization != SystemNotificationAuthorization.allowed) {
      return false;
    }
    await _update('setEnabled', {'enabled': enabled});
    return snapshot.enabled == enabled;
  }

  Future<void> setMuted(String thread, bool muted) async {
    if (thread.isEmpty) return;
    await _update('setMuted', {'threadId': thread, 'muted': muted});
  }

  Future<void> openSystemSettings() async {
    try {
      await _channel.invokeMethod<void>('openSettings');
    } on MissingPluginException {
      // The inline unread list remains the fallback when native settings are unavailable.
    } on PlatformException {
      // Permission refresh on app resume will reflect any system-side change.
    }
  }

  Future<void> notifyUnread(String thread, int tail) async {
    if (thread.isEmpty ||
        tail <= 0 ||
        !snapshot.canNotify ||
        snapshot.isMuted(thread)) {
      return;
    }
    final key = '$thread:$tail';
    if (!_delivered.add(key)) return;
    try {
      await _channel.invokeMethod<void>('showUnread', {
        'threadId': thread,
        'tail': tail,
      });
    } on MissingPluginException {
      _delivered.remove(key);
    } on PlatformException {
      _delivered.remove(key);
    }
  }

  Future<void> _update(String method, Map<String, Object> arguments) async {
    try {
      final result = await _channel.invokeMapMethod<Object?, Object?>(
        method,
        arguments,
      );
      if (result != null) snapshot = SystemNotificationSnapshot.fromMap(result);
    } on MissingPluginException {
      snapshot = const SystemNotificationSnapshot.unsupported();
    } on PlatformException {
      snapshot = const SystemNotificationSnapshot.unsupported();
    }
    notifyListeners();
  }
}
