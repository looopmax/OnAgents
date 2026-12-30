import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/settings/remote_sessions_page.dart';
import 'package:onagents_platform/onagents_platform.dart';

class FakeRemoteSyncClient implements RemoteSyncClient {
  bool enabled = true;
  bool deviceOnly = true;
  int reads = 0;
  final List<String> sent = [];
  final List<RemoteSession> sessions = [
    RemoteSession(
      sessionUid: 's_aaaabbbbcccc',
      originDeviceId: '11111111-2222-3333-4444-555555555555',
      latestTask: 2,
      sequence: 3,
      accepted: 1,
      updatedAt: 1700000000,
    ),
  ];

  @override
  Future<Map<String, dynamic>> status() async => {
    'online': true,
    'device_only': deviceOnly,
    'live_connected': true,
    'task_sync_enabled': enabled,
    'device_uuid': 'aaaaaaaa-1111',
    'session_pushes': 2,
    'session_events_pulled': 4,
    'relay_sent': 1,
    'relay_received': 1,
  };

  @override
  Future<List<RemoteSession>> listSessions({int limit = 100}) async {
    reads++;
    return sessions;
  }

  @override
  Future<List<RemoteSessionEvent>> listEvents(
    String sessionUid, {
    int limit = 200,
  }) async => [
    RemoteSessionEvent(
      seq: 1,
      taskId: 1,
      created: 1700000000,
      taskData: const {
        'task': {
          'row': {'goal': '调研多设备同步方案'},
          'drafts': [
            {'text': '初步结论是使用 Supabase 做协调。'},
          ],
        },
      },
    ),
  ];

  @override
  Future<Map<String, dynamic>> sendContinuation(
    String sessionUid,
    String text,
  ) async {
    sent.add('$sessionUid::$text');
    return {'routed': 'device', 'envelope_id': 'e-test'};
  }
}

void main() {
  testWidgets('disabled task sync never queries or displays the old mirror', (
    tester,
  ) async {
    final fake = FakeRemoteSyncClient()..deviceOnly = false;
    await tester.pumpWidget(
      MaterialApp(home: RemoteSessionsPage(client: fake)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('请升级本机 Harness'), findsOneWidget);
    expect(fake.reads, 0);
    fake.deviceOnly = true;
    fake.enabled = false;
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('本机未开启任务同步'), findsOneWidget);
    expect(fake.reads, 0);
    fake.enabled = true;
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(fake.reads, 1);
    await tester.tap(
      find.byKey(const ValueKey('remote-session-s_aaaabbbbcccc')),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('调研多设备同步方案'), findsOneWidget);
    fake.enabled = false;
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(fake.reads, 1);
    expect(find.textContaining('调研多设备同步方案'), findsNothing);
    expect(find.byKey(const ValueKey('continuation-send')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'RemoteSessionsPage lists synced sessions, opens events and sends continuation',
    (tester) async {
      final fake = FakeRemoteSyncClient();
      await tester.pumpWidget(
        MaterialApp(home: RemoteSessionsPage(client: fake)),
      );
      await tester.pumpAndSettle();

      expect(find.text('跨设备会话'), findsOneWidget);
      expect(find.textContaining('源设备'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('remote-session-s_aaaabbbbcccc')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('调研多设备同步方案'), findsOneWidget);
      expect(find.textContaining('初步结论是使用 Supabase'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('continuation-input')),
        '补充移动端离线场景',
      );
      await tester.tap(find.byKey(const ValueKey('continuation-send')));
      await tester.pumpAndSettle();

      expect(fake.sent, ['s_aaaabbbbcccc::补充移动端离线场景']);
      expect(find.textContaining('接续请求已在本机排队'), findsOneWidget);
    },
  );
}
