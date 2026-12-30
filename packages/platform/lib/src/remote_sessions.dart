import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'desktop_socket.dart';

String defaultSyncSocketPath() => DesktopSocket.sync.path;

class RemoteSession {
  RemoteSession({
    required this.sessionUid,
    required this.originDeviceId,
    required this.latestTask,
    required this.sequence,
    required this.accepted,
    required this.updatedAt,
  });

  final String sessionUid;
  final String originDeviceId;
  final int latestTask;
  final int sequence;
  final int accepted;
  final int updatedAt;

  factory RemoteSession.fromJson(Map<String, dynamic> j) => RemoteSession(
    sessionUid: j['session_uid'] as String? ?? '',
    originDeviceId: j['origin_device_id'] as String? ?? '',
    latestTask: (j['latest_task'] as num?)?.toInt() ?? 0,
    sequence: (j['sequence'] as num?)?.toInt() ?? 0,
    accepted: (j['accepted'] as num?)?.toInt() ?? 0,
    updatedAt: (j['updated_at'] as num?)?.toInt() ?? 0,
  );
}

class RemoteSessionEvent {
  RemoteSessionEvent({
    required this.seq,
    required this.taskId,
    required this.created,
    required this.taskData,
  });

  final int seq;
  final int taskId;
  final int created;
  final Map<String, dynamic> taskData;

  String get goal {
    final task = taskData['task'];
    if (task is Map) {
      final row = task['row'];
      if (row is Map && row['goal'] is String) return row['goal'] as String;
    }
    if (taskData['goal'] is String) return taskData['goal'] as String;
    return '第 $seq 步（任务 #$taskId）';
  }

  String get replyText {
    final task = taskData['task'];
    if (task is Map && task['drafts'] is List) {
      final drafts = task['drafts'] as List;
      for (var i = drafts.length - 1; i >= 0; i--) {
        final d = drafts[i];
        if (d is Map &&
            d['text'] is String &&
            (d['text'] as String).isNotEmpty) {
          return d['text'] as String;
        }
      }
    }
    return '';
  }

  factory RemoteSessionEvent.fromJson(Map<String, dynamic> j) =>
      RemoteSessionEvent(
        seq: (j['seq'] as num?)?.toInt() ?? 0,
        taskId: (j['task_id'] as num?)?.toInt() ?? 0,
        created: (j['created'] as num?)?.toInt() ?? 0,
        taskData: (j['task_data'] as Map?)?.cast<String, dynamic>() ?? const {},
      );
}

abstract class RemoteSyncClient {
  Future<Map<String, dynamic>> status();
  Future<List<RemoteSession>> listSessions({int limit = 100});
  Future<List<RemoteSessionEvent>> listEvents(
    String sessionUid, {
    int limit = 200,
  });
  Future<Map<String, dynamic>> sendContinuation(String sessionUid, String text);
}

class UnixSyncRpcClient implements RemoteSyncClient {
  UnixSyncRpcClient({
    String? socketPath,
    this.timeout = const Duration(seconds: 8),
  }) : socketPath = socketPath ?? defaultSyncSocketPath();

  final String socketPath;
  final Duration timeout;

  Future<dynamic> call(String method, [Map<String, dynamic>? params]) async {
    if (socketPath.isEmpty) throw StateError('本机用户目录无效或路径过长。');
    final endpoint = InternetAddress(
      socketPath,
      type: InternetAddressType.unix,
    );
    Socket? socket;
    try {
      socket = await Socket.connect(endpoint, 0, timeout: timeout);
    } catch (_) {
      throw StateError('本机 Host 同步接口未连接，请确认本机服务已启动。');
    }
    final buffer = <int>[];
    var foundEnd = false;
    final done = Completer<void>();
    late StreamSubscription<List<int>> sub;
    try {
      sub = socket.listen(
        (chunk) {
          if (done.isCompleted) return;
          final start = buffer.length;
          buffer.addAll(chunk);
          for (var i = start; i < buffer.length; i++) {
            if (buffer[i] == 10) {
              foundEnd = true;
              break;
            }
          }
          if ((foundEnd || buffer.length > 4 * 1024 * 1024) &&
              !done.isCompleted) {
            done.complete();
          }
        },
        onError: (Object e) {
          if (!done.isCompleted) done.completeError(e);
        },
        onDone: () {
          if (!done.isCompleted) done.complete();
        },
      );
      socket.add(
        utf8.encode(
          '${jsonEncode({'method': method, 'params': params ?? {}})}\n',
        ),
      );
      await socket.flush();
      await done.future.timeout(timeout);
    } on TimeoutException {
      throw StateError('本机 Host 同步接口响应超时。');
    } finally {
      unawaited(sub.cancel().catchError((_) {}));
      socket.destroy();
    }
    if (!foundEnd) {
      throw StateError('本机 Host 同步接口返回不完整。');
    }
    final nl = buffer.indexOf(10);
    final raw = utf8.decode(buffer.sublist(0, nl), allowMalformed: true);
    final parsed = jsonDecode(raw);
    if (parsed is! Map<String, dynamic>) {
      throw StateError('同步接口响应格式无效。');
    }
    if (parsed['ok'] != true) {
      throw StateError(parsed['error']?.toString() ?? '同步请求失败');
    }
    return parsed['result'];
  }

  @override
  Future<Map<String, dynamic>> status() async {
    final r = await call('status');
    return (r as Map?)?.cast<String, dynamic>() ?? const {};
  }

  @override
  Future<List<RemoteSession>> listSessions({int limit = 100}) async {
    final r = await call('list_remote_sessions', {'limit': limit});
    if (r is! List) return const [];
    return r
        .whereType<Map>()
        .map((m) => RemoteSession.fromJson(m.cast<String, dynamic>()))
        .toList();
  }

  @override
  Future<List<RemoteSessionEvent>> listEvents(
    String sessionUid, {
    int limit = 200,
  }) async {
    final r = await call('list_remote_session_events', {
      'session_uid': sessionUid,
      'limit': limit,
    });
    if (r is! List) return const [];
    return r
        .whereType<Map>()
        .map((m) => RemoteSessionEvent.fromJson(m.cast<String, dynamic>()))
        .toList();
  }

  @override
  Future<Map<String, dynamic>> sendContinuation(
    String sessionUid,
    String text,
  ) async {
    final r = await call('send_peer_continuation', {
      'session_uid': sessionUid,
      'text': text,
    });
    return (r as Map?)?.cast<String, dynamic>() ?? const {};
  }
}
