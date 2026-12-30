import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_platform/onagents_platform.dart';

void main() {
  test(
    'UnixSyncRpcClient roundtrips methods over real Unix socket and surfaces errors',
    () async {
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final path = '/tmp/onagents-sync-test-$pid-$stamp.sock';
      final server = await ServerSocket.bind(
        InternetAddress(path, type: InternetAddressType.unix),
        0,
      );
      final sub = server.listen((socket) {
        socket.listen((data) {
          final req =
              jsonDecode(utf8.decode(data).trim()) as Map<String, dynamic>;
          final method = req['method'];
          Map<String, dynamic> reply;
          if (method == 'send_peer_continuation') {
            reply = {'ok': false, 'error': '本机未找到该会话'};
          } else if (method == 'list_remote_sessions') {
            reply = {
              'ok': true,
              'result': [
                {
                  'session_uid': 's_abc',
                  'origin_device_id': 'dev-1',
                  'latest_task': 3,
                  'accepted': 2,
                  'sequence': 4,
                  'memory': null,
                  'updated_at': 1700000000,
                },
              ],
            };
          } else {
            reply = {
              'ok': true,
              'result': {'session_pushes': 3},
            };
          }
          socket.add(utf8.encode('${jsonEncode(reply)}\n'));
          socket.flush();
        });
      });

      try {
        final client = UnixSyncRpcClient(
          socketPath: path,
          timeout: const Duration(seconds: 5),
        );
        final st = await client.status();
        expect(st['session_pushes'], 3);
        final sessions = await client.listSessions();
        expect(sessions.length, 1);
        expect(sessions.first.sessionUid, 's_abc');
        expect(sessions.first.sequence, 4);
        await expectLater(
          () => client.sendContinuation('s_missing', 'hi'),
          throwsA(isA<StateError>()),
        );
      } finally {
        await sub.cancel();
        await server.close();
        final f = File(path);
        if (f.existsSync()) f.deleteSync();
      }
    },
  );

  test(
    'UnixSyncRpcClient reports friendly error when socket missing',
    () async {
      final client = UnixSyncRpcClient(
        socketPath: '/tmp/onagents-no-such-$pid.sock',
        timeout: const Duration(seconds: 2),
      );
      expect(() => client.status(), throwsA(isA<StateError>()));
    },
  );

  test('RemoteSessionEvent extracts goal and reply text from Record JSON', () {
    final ev = RemoteSessionEvent.fromJson({
      'seq': 2,
      'task_id': 9,
      'created': 123,
      'task_data': {
        'task': {
          'row': {'goal': '写一份总结'},
          'drafts': [
            {'text': '草稿一'},
            {'text': '最终正文'},
          ],
        },
      },
    });
    expect(ev.goal, '写一份总结');
    expect(ev.replyText, '最终正文');
  });
}
