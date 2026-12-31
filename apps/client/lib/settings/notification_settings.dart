import 'package:flutter/material.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

import '../workspace/controller.dart';
import 'rows.dart';

class NotificationSettings extends StatefulWidget {
  const NotificationSettings({super.key, required this.state});
  final WorkspaceController state;

  @override
  State<NotificationSettings> createState() => _NotificationSettingsState();
}

class _NotificationSettingsState extends State<NotificationSettings>
    with WidgetsBindingObserver {
  SystemNotifications get notifications => SystemNotifications.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    notifications.addListener(_changed);
    widget.state.addListener(_changed);
    notifications.refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) notifications.refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    notifications.removeListener(_changed);
    widget.state.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _toggleEnabled(bool enabled) async {
    await notifications.setEnabled(enabled);
    if (!mounted) return;
    if (enabled &&
        notifications.snapshot.authorization ==
            SystemNotificationAuthorization.denied) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('系统未允许通知。未读消息仍会显示在应用内。')));
    }
  }

  String _permissionCaption(SystemNotificationSnapshot snapshot) =>
      switch (snapshot.authorization) {
        SystemNotificationAuthorization.notDetermined =>
          '开启后请求系统授权；通知只提示有新消息，不包含消息正文。',
        SystemNotificationAuthorization.denied => '系统已关闭通知。未读消息仍在侧栏和会话中显示。',
        SystemNotificationAuthorization.allowed when snapshot.enabled =>
          '只提示有新消息，不包含消息正文。',
        SystemNotificationAuthorization.allowed => '已获系统授权，可随时开启或关闭。',
        SystemNotificationAuthorization.unsupported => '系统通知仅支持 macOS 和 iOS。',
      };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AnimatedBuilder(
        animation: notifications,
        builder: (context, _) {
          final snapshot = notifications.snapshot;
          return SettingsBlock('系统通知', [
            SettingsRow(
              '允许系统通知',
              _permissionCaption(snapshot),
              control: Switch(
                key: const ValueKey('system-notifications-enabled'),
                value: snapshot.canNotify,
                onChanged:
                    snapshot.authorization ==
                        SystemNotificationAuthorization.unsupported
                    ? null
                    : _toggleEnabled,
              ),
            ),
            if (snapshot.authorization ==
                SystemNotificationAuthorization.denied)
              SettingsRow(
                '前往系统设置',
                '重新允许 OnAgents 发送通知',
                action: notifications.openSystemSettings,
              ),
          ]);
        },
      ),
      AnimatedBuilder(
        animation: widget.state,
        builder: (context, _) {
          final groups = widget.state.book.groups;
          return SettingsBlock('按会话静音', [
            if (groups.isEmpty)
              const SettingsRow('还没有群组', '加入群组后可单独关闭该群的系统提醒。')
            else
              for (final group in groups)
                AnimatedBuilder(
                  animation: notifications,
                  builder: (context, _) => SettingsRow(
                    group.name,
                    '有新消息时不发送系统提醒',
                    key: ValueKey('notification-mute-${group.id}'),
                    control: Switch(
                      key: ValueKey('notification-mute-toggle-${group.id}'),
                      value: notifications.snapshot.isMuted(
                        'group/${group.id}',
                      ),
                      onChanged: (muted) =>
                          notifications.setMuted('group/${group.id}', muted),
                    ),
                  ),
                ),
          ]);
        },
      ),
      const SizedBox(height: 14),
      Text(
        '系统权限变化会在应用回到前台时重新读取。关闭或拒绝通知不会清除未读数。',
        style: type(13, color: subtle),
      ),
    ],
  );
}
