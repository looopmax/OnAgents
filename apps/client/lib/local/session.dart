import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';

import 'generated/local.pb.dart';
import 'transport.dart';

const _workingStages = {
  InstallStage.COPYING,
  InstallStage.DOWNLOADING,
  InstallStage.VERIFYING,
  InstallStage.TESTING,
};

class LocalSession extends ChangeNotifier {
  LocalSession(this.transport);
  final LocalTransport transport;
  final _random = Random.secure();
  Timer? _timer;
  int _generation = 0;
  bool _disposed = false;
  bool connecting = false, online = false, sending = false;
  String error = '';
  Snapshot? view;
  int offset = 0;
  int _selected = 0;

  Task? get task => view?.hasSelected() == true ? view!.selected : null;
  bool get installing => _workingStages.contains(view?.model.stage);
  bool get ready => online && view?.model.stage == InstallStage.READY;
  bool get working => installing || (view?.busyTask ?? 0) != 0;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void clearError() {
    error = '';
    _notify();
  }

  Command _sync(int id, int page) =>
      Command(version: 1, operation: Operation.SYNC, taskId: id, offset: page);

  void _poll() {
    _timer?.cancel();
    if (!online || _disposed) return;
    final delay = working
        ? const Duration(milliseconds: 320)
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
  Future<void> connect() async {
    if (_disposed || connecting || sending || online) return;
    final generation = ++_generation;
    _timer?.cancel();
    connecting = true;
    error = '';
    _notify();
    try {
      for (var attempt = 0; ; attempt++) {
        if (_disposed || _generation != generation) return;
        try {
          final result = await transport.request(_sync(_selected, offset));
          if (_disposed || _generation != generation) return;
          _update(result);
          break;
        } on HarnessUnavailable {
          if (_disposed || _generation != generation || attempt >= 200) rethrow;
          if (attempt == 0) await transport.start();
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
      }
    } on FormatException {
      error = '无法识别本机服务的回执。请检查版本。';
    } catch (_) {
      online = false;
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
    String? text,
    List<String>? paths,
    String? expectedActivity,
  }) async {
    if (!online || sending || _disposed) return false;
    ++_generation;
    _timer?.cancel();
    error = '';
    sending = true;
    _notify();
    final command = Command(
      version: 1,
      operation: op,
      commandId: List.generate(
        16,
        (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join(),
      taskId: op == Operation.START ? 0 : target?.row.id ?? _selected,
      revision: target?.row.revision,
      draftVersion: target?.drafts.lastOrNull?.version,
      member: member,
      text: text,
      paths: paths,
      expectedActivity: expectedActivity,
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

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
