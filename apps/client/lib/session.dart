import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:onagents_demo/onagents_demo.dart';

final sessionProvider = ChangeNotifierProvider((ref) => Session());
const remoteUrl = String.fromEnvironment('DEMO_WSS');
const certificate = String.fromEnvironment('DEMO_CA_DER');

enum Connection { syncing, online, offline }

class _DraftPost extends ValueNotifier<String> {
  _DraftPost(this.post) : super('');
  final Post post;
  int next = 0;
}

/// A fragment only rebuilds its own text. Identity and order change much
/// less frequently than the text; the timeline observes those separately.
class StreamPosts extends ChangeNotifier {
  final _pending = <String, _DraftPost>{};
  final _structure = ValueNotifier<int>(0);
  Listenable get structure => _structure;
  Iterable<Post> get posts => _pending.values.map((entry) => entry.post);
  ValueListenable<String> textFor(String id) => _pending[id]!;

  void add(TextDelta part) {
    final id = part.postId;
    final previous = _pending[id];
    if ((previous?.next ?? 0) != part.index ||
        (previous != null && previous.post.author != part.author)) {
      return;
    }
    final item =
        previous ??
        _DraftPost(
          Post(id: id, author: part.author, time: timeLabel(DateTime.now())),
        );
    item.post.text += part.fragment;
    item.value = item.post.text;
    item.next++;
    if (previous == null) {
      _pending[id] = item;
      _structure.value++;
    }
    notifyListeners();
  }

  void reconcile(Room? room) {
    final before = _pending.length;
    _pending.removeWhere((id, item) {
      final drop =
          room?.current?.phase != Phase.RUNNING ||
          room!.posts.any((p) => p.id == id);
      if (drop) item.dispose();
      return drop;
    });
    if (_pending.length == before) return;
    _structure.value++;
    notifyListeners();
  }

  @override
  void dispose() {
    for (final entry in _pending.values) {
      entry.dispose();
    }
    _structure.dispose();
    super.dispose();
  }
}

class Session extends ChangeNotifier {
  Session({
    this.endpoint = remoteUrl,
    this.ca = certificate,
    this.connectRemote = secureLink,
    DemoEngine? engine,
  }) : _engine = engine ?? DemoEngine() {
    unawaited(connect());
  }
  final String endpoint, ca;
  final DemoLink Function(String url, {String certificate}) connectRemote;
  bool _resumeConnection = false;
  final DemoEngine _engine;
  final _random = Random.secure();
  final _live = <String, StreamPosts>{};
  final drafts = <String, String>{};
  final selections = <String, Set<int>>{};
  int generation = 0;
  DemoLink? _link;
  StreamSubscription<ServerFrame>? _subscription;
  Timer? _retry, _deadline;
  bool _disposed = false;
  String? _pending;
  String? notice;
  int _attempt = 0;
  Connection status = Connection.syncing;
  Workspace? workspace;
  String? focus;
  bool get online => status == Connection.online;
  bool get busy => _pending != null;
  bool get ready => online && !busy;
  bool get network => endpoint.isNotEmpty;
  StreamPosts live(String room) => _live.putIfAbsent(room, StreamPosts.new);

  void suspendForBackground() {
    if (!network || (status == Connection.offline && _retry == null)) return;
    _resumeConnection = true;
    disconnect();
  }

  void resumeFromBackground() {
    if (!_resumeConnection) return;
    _resumeConnection = false;
    unawaited(connect());
  }

  Future<void> connect() async {
    if (_disposed) return;
    _detach();
    status = Connection.syncing;
    notifyListeners();
    try {
      final link = network
          ? connectRemote(endpoint, certificate: ca)
          : LocalLink(_engine);
      _link = link;
      _subscription = link.frames.listen(
        (frame) {
          if (_link == link) _receive(frame);
        },
        onError: (Object _) {
          if (_link == link) disconnect(retry: true);
        },
        onDone: () {
          if (_link == link) disconnect(retry: true);
        },
      );
      _deadline = Timer(
        const Duration(seconds: 10),
        () => disconnect(retry: true),
      );
      try {
        await link.connect();
      } catch (_) {
        if (_link == link) disconnect(retry: true);
      }
    } catch (_) {
      disconnect();
    }
  }

  void _receive(ServerFrame frame) {
    if (_disposed) return;
    if (frame.hasDelta()) {
      if (online) live(frame.delta.roomId).add(frame.delta);
      return;
    }
    if (!frame.hasSnapshot() || frame.snapshot.rooms.isEmpty) {
      disconnect();
      return;
    }
    _attempt = 0;
    if (status == Connection.syncing) _deadline?.cancel();
    status = Connection.online;
    workspace = frame.snapshot;
    final pendingIds = workspace!.rooms
        .where(
          (r) =>
              r.current?.phase == Phase.REQUESTED ||
              r.current?.phase == Phase.DECLINED,
        )
        .map((r) => r.current!.id)
        .toSet();
    selections.removeWhere((key, _) => !pendingIds.contains(key));
    for (final item in _live.entries) {
      item.value.reconcile(workspace!.findRoom(item.key));
    }
    if (_pending == frame.commandId) {
      _pending = null;
      _deadline?.cancel();
      if (frame.error.isNotEmpty) notice = frame.error;
      if (frame.focusId.isNotEmpty && frame.error.isEmpty) {
        focus = frame.focusId;
      }
    }
    notifyListeners();
  }

  bool submit(
    Action action, {
    Room? room,
    String? text,
    String? target,
    Iterable<int>? files,
    Agent? agent,
    RoomSpec? spec,
    int? version,
    Task? expected,
  }) {
    if (!ready) return false;
    final task = expected ?? room?.current;
    final id = List.generate(
      4,
      (_) => _random.nextInt(0x100000000).toRadixString(16).padLeft(8, '0'),
    ).join();
    final command = ClientCommand(
      protocolVersion: wireVersion,
      commandId: id,
      action: action,
      roomId: room?.spec.id,
      text: text,
      targetId: target,
      sources: files,
      agent: agent,
      room: spec,
      taskId: task?.id,
      revision: task?.revision,
      artifactVersion: version ?? task?.reports.lastOrNull?.version,
    );
    if (action == Action.RESET) {
      generation++;
      drafts.clear();
      selections.clear();
    }
    _pending = id;
    _deadline = Timer(
      const Duration(seconds: 8),
      () => disconnect(retry: true),
    );
    try {
      _link!.send(command);
    } catch (_) {
      disconnect(retry: true);
      return false;
    }
    notifyListeners();
    return true;
  }

  void disconnect({bool retry = false}) {
    if (_disposed) return;
    if (busy) notice = '结果待确认，重新连接后请核对任务状态。';
    _pending = null;
    _detach();
    status = Connection.offline;
    for (final entry in _live.values) {
      entry.reconcile(null);
    }
    if (retry && network) {
      _retry = Timer(
        Duration(seconds: min(16, 1 << min(_attempt++, 4))),
        connect,
      );
    }
    notifyListeners();
  }

  void _detach() {
    _deadline?.cancel();
    _retry?.cancel();
    _retry = null;
    final old = _link;
    _link = null;
    unawaited(_subscription?.cancel());
    unawaited(old?.close());
  }

  @override
  void dispose() {
    _disposed = true;
    _detach();
    _engine.dispose();
    for (final item in _live.values) {
      item.dispose();
    }
    super.dispose();
  }
}
