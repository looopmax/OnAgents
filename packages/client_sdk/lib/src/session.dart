import 'dart:async';
import 'dart:math';

import 'generated/agent_ui.pb.dart';
import 'generated/local.pb.dart';
import 'transport.dart';

const _workingStages = {
  InstallStage.COPYING,
  InstallStage.DOWNLOADING,
  InstallStage.VERIFYING,
  InstallStage.TESTING,
};

class LocalSession {
  LocalSession(this.transport);
  final LocalTransport transport;
  final _changes = StreamController<void>.broadcast();

  /// Listen for invalidations and read the current snapshot from this session.
  Stream<void> get changes => _changes.stream;

  final _random = Random.secure();
  Timer? _timer;
  int _generation = 0;
  bool _disposed = false;
  bool connecting = false, online = false, sending = false;
  int? _legacyVersion;
  bool get legacy => _legacyVersion != null;
  String error = '';
  Snapshot? view;
  int offset = 0;
  int _selected = 0;

  Task? get task => view?.hasSelected() == true ? view!.selected : null;
  bool get installing => _workingStages.contains(view?.model.stage);
  bool get ready => online && view?.model.stage == InstallStage.READY;
  bool get working => installing || (view?.busyTask ?? 0) != 0;

  void _notify() {
    if (!_disposed) _changes.add(null);
  }

  void clearError() {
    error = '';
    _notify();
  }

  Command _sync(int id, int page) => Command(
    version: protocolVersion,
    operation: Operation.SYNC,
    taskId: id,
    offset: page,
  );

  String _commandId() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  // Only after explicit confirmation. The v1 Host checks expectedActivity
  // atomically, so a job started during this exchange cannot be interrupted.
  Future<bool> _stopIdleLegacy() async {
    final version = _legacyVersion!;
    final Reply old;
    try {
      old = await transport.request(
        Command(version: version, operation: Operation.SYNC),
      );
    } on HarnessUnavailable {
      return true;
    }
    if (_disposed) return false;
    if (old.version != version || !old.hasSnapshot() || old.error.isNotEmpty) {
      throw const FormatException();
    }
    final view = old.snapshot;
    if (view.activityId.isNotEmpty ||
        view.busyTask != 0 ||
        _workingStages.contains(view.model.stage)) {
      error = '旧版本机服务仍在工作。请等任务或模型安装结束后再升级。';
      return false;
    }
    final stopped = await transport.request(
      Command(
        version: version,
        commandId: _commandId(),
        operation: Operation.STOP_HOST,
        expectedActivity: '',
      ),
    );
    if (stopped.version != version ||
        !stopped.stopping ||
        stopped.error.isNotEmpty) {
      error = '旧版本机服务状态有变化，请检查后重试。';
      return false;
    }
    // Let the previous listener release its socket and the user lock.
    await Future<void>.delayed(const Duration(milliseconds: 150));
    return true;
  }

  void _poll() {
    _timer?.cancel();
    if (!online || _disposed) return;
    final delay = working
        ? const Duration(milliseconds: 320)
        : view?.hasDiscovery() == true
        ? const Duration(seconds: 1)
        : const Duration(seconds: 4);
    _timer = Timer(delay, () => refresh());
  }

  void _update(Reply reply) {
    if (reply.error.isNotEmpty) {
      error = reply.error;
    } else if (reply.hasSnapshot()) {
      view = reply.snapshot;
      _selected = task?.row.id ?? 0;
      online = true;
    } else if (reply.stopping) {
      online = false;
    }
  }

  /// The primary client probes first. Only a missing listener permits one
  /// launch. Repeated probes are read-only, even if a previous command failed.
  Future<void> connect({bool upgrade = false}) async {
    if (_disposed || connecting || sending || online) return;
    if (upgrade && !legacy) return;
    final generation = ++_generation;
    _timer?.cancel();
    connecting = true;
    error = '';
    _notify();
    try {
      if (upgrade && !await _stopIdleLegacy()) return;
      _legacyVersion = null;
      var launched = false;
      for (var attempt = 0; ; attempt++) {
        if (_disposed || _generation != generation) return;
        try {
          final result = await transport.request(_sync(_selected, offset));
          if (_disposed || _generation != generation) return;
          _update(result);
          break;
        } on LegacyHarness {
          if (!upgrade || attempt >= 20 || launched) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 150));
        } on HarnessUnavailable {
          if (_disposed || _generation != generation || attempt >= 200) rethrow;
          if (!launched) {
            launched = true;
            await transport.start();
          }
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
      }
    } on LegacyHarness catch (old) {
      _legacyVersion = old.version;
      error = '检测到旧版本机服务。升级后可继续使用已有成员和任务记录。';
    } on FormatException {
      _legacyVersion = null;
      error = '无法识别本机服务的回执。请检查版本。';
    } catch (_) {
      online = false;
      _legacyVersion = null;
      error = '无法连接本机服务。请检查安装包、本机数据目录权限或磁盘空间。';
    } finally {
      connecting = false;
      _notify();
      _poll();
    }
  }

  Future<void> refresh({int? select, int? page}) async {
    if (!online || sending || _disposed) return;
    final generation = ++_generation;
    _timer?.cancel();
    try {
      final reply = await transport.request(
        _sync(select ?? _selected, page ?? offset),
      );
      if (generation != _generation || _disposed) return;
      _update(reply);
      if (page != null && reply.error.isEmpty) offset = page;
    } catch (_) {
      if (generation != _generation || _disposed) return;
      online = false;
      error = '与本机服务断开。重新连接后可核对任务状态。';
    } finally {
      if (generation == _generation) {
        _notify();
        _poll();
      }
    }
  }

  /// The caller supplies the version it actually displayed. An intervening
  /// refresh must never retarget an approval, revision or acceptance.
  Future<bool> submit(
    Operation op, {
    Task? target,
    Member? member,
    Team? team,
    String? text,
    List<String>? paths,
    String? expectedActivity,
    bool requestInput = false,
    UiEvent? uiEvent,
    DeviceProfile? device,
  }) async {
    if (!online || sending || _disposed) return false;
    ++_generation;
    _timer?.cancel();
    error = '';
    sending = true;
    _notify();
    final command = Command(
      version: protocolVersion,
      operation: op,
      commandId: _commandId(),
      taskId: op == Operation.START ? 0 : target?.row.id ?? _selected,
      revision: device?.revision ?? target?.row.revision,
      deviceId: device?.id,
      draftVersion: target?.drafts.lastOrNull?.version,
      member: member,
      team: op == Operation.START && team != null
          ? Team(id: team.id, revision: team.revision)
          : team,
      text: text,
      paths: paths,
      expectedActivity: expectedActivity,
      requestInput: requestInput,
      uiEvent: uiEvent,
      continueFrom: op == Operation.START ? target?.row.id : null,
      offset: offset,
    );
    try {
      final reply = await transport.request(command);
      if (_disposed) return false;
      _update(reply);
      if (reply.error.isEmpty && op == Operation.START) offset = 0;
      return reply.error.isEmpty;
    } catch (_) {
      online = false;
      error = '没有收到操作回执。请重新连接并核对结果，操作不会自动重发。';
      return false;
    } finally {
      sending = false;
      _notify();
      _poll();
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    unawaited(_changes.close());
  }
}
