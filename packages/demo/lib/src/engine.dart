import 'dart:async';
import 'dart:convert';

import 'generated/demo.pb.dart';
import 'sample.dart';

/// A bounded, in-memory scenario. No model, device or filesystem access.
/// Both transports execute the same commands and emit the same snapshots.
class DemoEngine {
  DemoEngine({this.interval = const Duration(milliseconds: 55)}) {
    _reset();
  }

  final Duration interval;
  final _frames = StreamController<ServerFrame>.broadcast(sync: true);
  final _timers = <String, Timer>{};
  final _seen = <String, ({String bytes, String focus, String error})>{};
  late Workspace _state;
  int _seq = 0, _serial = 0;

  Stream<ServerFrame> get frames => _frames.stream;
  ServerFrame snapshot({
    String command = '',
    String focus = '',
    String error = '',
  }) => ServerFrame(
    protocolVersion: wireVersion,
    seq: _seq,
    snapshot: _state.deepCopy(),
    commandId: command,
    focusId: focus,
    error: error,
  );

  void dispose() {
    _stopTimers();
    _frames.close();
  }

  void _stopTimers() {
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
  }

  String _id(String prefix) => '$prefix-${++_serial}';

  void _reset() {
    _stopTimers();
    _state = sampleWorkspace();
    _start(_state.rooms.first, defaultGoal);
  }

  /// Synchronous commit. Retransmissions receive the current state, never
  /// an old snapshot that might undo a subsequent decision.
  ServerFrame dispatch(ClientCommand command) {
    final id = command.commandId;
    if (command.protocolVersion != wireVersion) {
      return ServerFrame(
        protocolVersion: wireVersion,
        commandId: id,
        error: '协议版本不兼容',
      );
    }
    if (command.action == Action.SYNC) return snapshot(command: id);
    if (id.isEmpty || id.length > 128) return snapshot(error: '无效的操作标识');
    final bytes = base64Encode(command.writeToBuffer());
    final seen = _seen[id];
    if (seen != null) {
      return snapshot(
        command: id,
        focus: seen.focus,
        error: seen.bytes == bytes ? seen.error : '操作标识已被使用',
      );
    }
    String focus = '', error = '';
    try {
      focus = _apply(command);
      _seq++;
    } on _Invalid catch (e) {
      error = e.reason;
    }
    if (_seen.length >= 512) _seen.remove(_seen.keys.first);
    _seen[id] = (bytes: bytes, focus: focus, error: error);
    return snapshot(command: id, focus: focus, error: error);
  }

  String _apply(ClientCommand c) {
    final a = c.action;
    final text = c.text.trim();
    _require(text.runes.length <= 500, '请将内容缩短至 500 字以内');
    if (a == Action.RESET) {
      _reset();
      return 'weekly';
    }
    if (a == Action.SAVE_AGENT) return _saveAgent(c.agent.deepCopy());
    if (a == Action.SAVE_ROOM) return _saveRoom(c.room.deepCopy());
    final room = _state.findRoom(c.roomId);
    if (room == null) throw _Invalid('会话不存在');
    if (a == Action.CHAT) {
      _require(text.isNotEmpty, '请输入消息');
      final who = c.targetId.isEmpty ? room.spec.lead : c.targetId;
      _require(room.spec.members.contains(who), '成员不在此会话中');
      _post(room, 'me', text);
      _post(
        room,
        who,
        room.active ? '收到，这条消息会留在聊天里，不会改动当前任务。' : '收到。想让我们协作整理周报，可以选择「发起任务」。',
      );
      return '';
    }
    if (a == Action.START) {
      _require(!room.active, '请先完成或取消当前任务');
      _require(text.isNotEmpty, '请填写任务目标');
      _start(room, text);
      return '';
    }
    final task = room.current;
    if (task == null ||
        task.id != c.taskId ||
        task.revision != c.revision ||
        task.finished) {
      throw _Invalid('任务状态已变化，请刷新后确认');
    }
    void expect(Phase p) => _require(task.phase == p, '当前阶段不能执行此操作');
    void expectReport() {
      expect(Phase.REVIEW);
      _require(task.reports.last.version == c.artifactVersion, '已有新版本，请查看最新草稿');
    }

    switch (a) {
      case Action.APPROVE:
        expect(Phase.REQUESTED);
        final ids = c.sources.toSet();
        _require(
          ids.isNotEmpty &&
              ids.length == c.sources.length &&
              ids.every((id) => id >= 1 && id <= sources.length),
          '请选择有效的样例记录',
        );
        task.sources.addAll(ids.toList()..sort());
        _post(room, 'system', '已允许本次只读 · ${ids.length} 份样例资料');
        _run(room, task);
      case Action.DENY:
        expect(Phase.REQUESTED);
        task.phase = Phase.DECLINED;
        _post(room, 'system', '已拒绝授权，未读取任何资料。');
      case Action.REOPEN:
        expect(Phase.DECLINED);
        task.phase = Phase.REQUESTED;
      case Action.WITHOUT_SOURCES:
        expect(Phase.DECLINED);
        _finish(room, task);
      case Action.PAUSE:
        expect(Phase.RUNNING);
        _timers.remove(task.id)?.cancel();
        task.phase = Phase.PAUSED;
      case Action.RESUME:
        expect(Phase.PAUSED);
        _run(room, task);
      case Action.CANCEL:
        _timers.remove(task.id)?.cancel();
        task.phase = Phase.CANCELLED;
        _post(room, 'system', '任务已取消，已共享的内容仍保留在会话中。');
      case Action.REVISE:
        expectReport();
        _require(text.isNotEmpty, '请填写修改意见');
        _post(room, 'me', text);
        _finish(room, task, request: text);
      case Action.ACCEPT:
        expectReport();
        task.phase = Phase.ACCEPTED;
        _post(room, 'system', '已验收 · 项目周报 v${c.artifactVersion}');
      default:
        throw _Invalid('未知操作');
    }
    task.revision++;
    return '';
  }

  String _saveAgent(Agent candidate) {
    candidate.name = candidate.name.trim();
    candidate.role = candidate.role.trim();
    _require(
      candidate.name.isNotEmpty &&
          candidate.name.runes.length <= 12 &&
          candidate.role.isNotEmpty &&
          candidate.role.runes.length <= 16 &&
          candidate.instructions.runes.length <= 300 &&
          candidate.style < 6,
      '请检查成员名称、角色和说明',
    );
    _require(
      !_state.agents.any(
        (a) => a.id != candidate.id && a.name == candidate.name,
      ),
      '成员名称已存在',
    );
    if (candidate.id.isEmpty) {
      candidate.id = _id('agent');
      _state.agents.add(candidate);
      _state.rooms.add(directRoom(candidate));
    } else {
      final i = _state.agents.indexWhere((a) => a.id == candidate.id);
      _require(i >= 0, '找不到该成员');
      _state.agents[i] = candidate;
    }
    return 'dm-${candidate.id}';
  }

  String _saveRoom(RoomSpec spec) {
    spec.name = spec.name.trim();
    _require(
      !spec.direct && spec.name.isNotEmpty && spec.name.runes.length <= 24,
      '请输入群名称',
    );
    _require(
      spec.members.length >= 2 &&
          spec.members.toSet().length == spec.members.length &&
          spec.members.contains(spec.lead) &&
          spec.members.every((id) => _state.agents.any((a) => a.id == id)),
      '至少选择两位不同成员并指定负责人',
    );
    if (spec.id.isEmpty) {
      spec.id = _id('room');
      _state.rooms.add(Room(spec: spec));
    } else {
      final old = _state.findRoom(spec.id);
      if (old == null || old.spec.direct) throw _Invalid('找不到该群');
      _require(!old.active, '请先结束当前任务，再调整群成员');
      old.spec = spec;
    }
    return spec.id;
  }

  void _start(Room room, String goal) {
    final lead = room.spec.lead;
    final others = room.spec.members.where((id) => id != lead).toList();
    final reader = others.firstOrNull ?? lead;
    final reviewer = others.length > 1 ? others[1] : lead;
    final task = Task(
      id: _id('task'),
      goal: goal,
      revision: 1,
      phase: Phase.REQUESTED,
      reader: reader,
      reviewer: reviewer,
    );
    room.tasks.add(task);
    _post(room, 'me', goal, task: task);
    if (room.spec.direct) {
      _post(room, lead, '我会核对本周记录，整理出一份带出处的周报。', task: task);
    } else {
      final check = reviewer == lead ? '我' : _state.member(reviewer).name;
      _post(
        room,
        lead,
        '我来写初稿。${_state.member(reader).name}整理记录，$check核对日期和风险。',
        task: task,
      );
    }
    _post(room, reader, '请确认我可以查阅哪些项目记录。', task: task);
  }

  void _post(
    Room room,
    String author,
    String text, {
    Task? task,
    String? reply,
    int? version,
    String? id,
  }) {
    room.posts.add(
      Post(
        id: id ?? _id('post'),
        author: author,
        text: text,
        taskId: task?.id,
        time: timeLabel(DateTime.now()),
        replyTo: reply,
        version: version,
      ),
    );
  }

  // Only emit checked, synthetic messages. A partial grant never produces
  // even a transient fragment of the other records.
  void _run(Room room, Task t) {
    t.phase = Phase.RUNNING;
    final conflict =
        t.sources.contains(1) &&
        t.sources.contains(2) &&
        t.reviewer != t.reader;
    final steps = [
      (t.reader, '已整理 ${t.sources.length} 份获准资料，未授权的记录不会用于周报。'),
      if (conflict) ...[
        (t.reviewer, '计划写的是周四，发布记录是周五。哪个是实际日期？'),
        (t.reader, '周四是计划日期，实际在周五上线。我已经标好两处来源。'),
      ],
      (
        t.reviewer,
        t.sources.length == 3 ? '日期和风险已核对，出处齐全。' : '已核对可用记录，缺失的信息将标为未核实。',
      ),
    ];
    final (author, body) = steps[t.step];
    final postId = _id('post');
    final part = body.runes.toList();
    var index = 0;
    _timers[t.id] = Timer.periodic(interval, (timer) {
      if (room.current != t || t.phase != Phase.RUNNING) {
        timer.cancel();
        return;
      }
      if (index < part.length) {
        final delta = TextDelta(
          roomId: room.spec.id,
          postId: postId,
          author: author,
          index: index,
          fragment: String.fromCharCode(part[index++]),
        );
        _frames.add(
          ServerFrame(protocolVersion: wireVersion, seq: _seq, delta: delta),
        );
        return;
      }
      timer.cancel();
      _timers.remove(t.id);
      _post(
        room,
        author,
        body,
        id: postId,
        task: t,
        reply: conflict && (t.step == 1 || t.step == 2)
            ? room.posts.lastWhere((p) => p.taskId == t.id).id
            : null,
      );
      t.step++;
      t.revision++;
      if (t.step == steps.length) {
        _finish(room, t);
      } else {
        _run(room, t);
      }
      _seq++;
      _frames.add(snapshot());
    });
  }

  void _finish(Room room, Task t, {String request = ''}) {
    final report = buildReport(t, request: request);
    t.reports.add(report);
    t.phase = Phase.REVIEW;
    _post(
      room,
      room.spec.lead,
      request.isEmpty ? '周报草稿已整理好，请查看并验收。' : '已按要求调整草稿，旧版已保留。',
      task: t,
      version: report.version,
    );
  }
}

class _Invalid implements Exception {
  _Invalid(this.reason);
  final String reason;
}

void _require(bool valid, String error) {
  if (!valid) throw _Invalid(error);
}
