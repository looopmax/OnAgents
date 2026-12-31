import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_platform/onagents_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MethodChannel channel;
  late SystemNotifications notifications;
  final calls = <MethodCall>[];
  var authorization = 'notDetermined';
  var enabled = false;
  final muted = <String>{};

  Map<String, Object> response() => {
    'authorization': authorization,
    'enabled': enabled,
    'mutedThreads': muted.toList(),
  };

  setUp(() {
    channel = const MethodChannel('system-notifications-test');
    notifications = SystemNotifications(channel: channel);
    authorization = 'notDetermined';
    enabled = false;
    muted.clear();
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          switch (call.method) {
            case 'state':
              return response();
            case 'requestPermission':
              authorization = 'allowed';
              return response();
            case 'setEnabled':
              enabled = (call.arguments as Map)['enabled'] as bool;
              return response();
            case 'setMuted':
              final arguments = call.arguments as Map;
              final thread = arguments['threadId'] as String;
              if (arguments['muted'] as bool) {
                muted.add(thread);
              } else {
                muted.remove(thread);
              }
              return response();
            case 'showUnread':
            case 'openSettings':
              return null;
            default:
              throw MissingPluginException();
          }
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    notifications.dispose();
  });

  test('permission is requested only from an explicit enable action', () async {
    await notifications.refresh();
    expect(calls.map((call) => call.method), ['state']);
    expect(await notifications.setEnabled(true), isTrue);
    expect(calls.map((call) => call.method), [
      'state',
      'requestPermission',
      'setEnabled',
    ]);
    expect(notifications.snapshot.canNotify, isTrue);
  });

  test(
    'denied permission keeps notifications off and reflects system changes',
    () async {
      authorization = 'denied';
      await notifications.refresh();
      expect(await notifications.setEnabled(true), isFalse);
      expect(calls.map((call) => call.method), ['state']);
      expect(
        notifications.snapshot.authorization,
        SystemNotificationAuthorization.denied,
      );
      await notifications.openSystemSettings();
      expect(calls.last.method, 'openSettings');
    },
  );

  test(
    'a changed system permission stops delivery on the next refresh',
    () async {
      authorization = 'allowed';
      enabled = true;
      await notifications.refresh();
      expect(notifications.snapshot.canNotify, isTrue);
      authorization = 'denied';
      await notifications.refresh();
      await notifications.notifyUnread('group/book', 8);
      expect(
        notifications.snapshot.authorization,
        SystemNotificationAuthorization.denied,
      );
      expect(calls.map((call) => call.method), ['state', 'state']);
    },
  );

  test(
    'per-thread mute is persistent and suppresses private-copy notices',
    () async {
      authorization = 'allowed';
      enabled = true;
      await notifications.refresh();
      await notifications.setMuted('group/book', true);
      await notifications.notifyUnread('group/book', 8);
      await notifications.notifyUnread('group/other', 8);
      await notifications.notifyUnread('group/other', 8);
      expect(calls.map((call) => call.method), [
        'state',
        'setMuted',
        'showUnread',
      ]);
      final notice = calls.last.arguments as Map;
      expect(notice, {'threadId': 'group/other', 'tail': 8});
    },
  );

  test(
    'global disable prevents delivery and can be enabled without a prompt when allowed',
    () async {
      authorization = 'allowed';
      enabled = true;
      await notifications.refresh();
      expect(await notifications.setEnabled(false), isTrue);
      await notifications.notifyUnread('group/book', 9);
      expect(calls.map((call) => call.method), ['state', 'setEnabled']);
      expect(notifications.snapshot.canNotify, isFalse);
    },
  );
}
