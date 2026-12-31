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
  LocalSession(this.transport, {this.requireDeviceOnly = false}) {
    if (transport case DeviceProfileChangeSource source) {
      _deviceProfileSubscription = source.deviceProfileChanges.listen(
        _applyDeviceProfile,
      );
    }
  }
  final bool requireDeviceOnly;
  final LocalTransport transport;
  final _changes = StreamController<void>.broadcast();
  StreamSubscription<DeviceProfile>? _deviceProfileSubscription;

  /// Listen for invalidations and read the current snapshot from this session.
  Stream<void> get changes => _changes.stream;

  final _random = Random.secure();
  Timer? _timer;
  int _generation = 0;
  bool _disposed = false;
  bool _paused = false;
  bool _stopped = false;
  bool _uncertain = false;

  bool get embedded => transport is ForegroundTransport;
  bool get stopped => _stopped;

  bool _current(int generation) =>
      !_disposed && !_paused && _generation == generation;

  /// Retire all pending replies without replaying a command. The native
  /// lifecycle owns the writer even when Dart is already suspended.
  void pause() {
    if (_disposed || !embedded || _paused) return;
    _paused = true;
    (transport as ForegroundTransport).pauseSync();
    _generation++;
    _timer?.cancel();
    _uncertain |= sending;
    online = connecting = sending = false;
    _notify();
  }

  Future<void> resume() async {
    if (_disposed || !embedded || !_paused) return;
    _paused = false;
    (transport as ForegroundTransport).resumeSync();
    if (!_stopped) await connect();
  }

  bool connecting = false, online = false, sending = false;
  int? _legacyVersion;
  bool get legacy => _legacyVersion != null;
  String error = '';
  bool lastStartQueued = false;
  Snapshot? view;
  int offset = 0;
  int _selected = 0;

  Task? get task => view?.hasSelected() == true ? view!.selected : null;
  bool get installing => _workingStages.contains(view?.model.stage);
  // Older v3 Linux hosts predate capability advertisement. Embedded hosts
  // require explicit opt-in. A capability is never an authorization.
  HostCapabilities? get _features =>
      view?.hasCapabilities() == true ? view!.capabilities : null;
  bool get supportsInference => _features?.inference ?? !embedded;
  bool get supportsModels => _features?.modelManagement ?? !embedded;
  bool get supportsDiscovery => _features?.nearbyDiscovery ?? !embedded;
  bool get ready =>
      online && supportsInference && view?.model.stage == InstallStage.READY;
  bool get working =>
      installing ||
      (view?.busyTask ?? 0) != 0 ||
      (view?.hosts.collaboration.activeId.isNotEmpty ?? false);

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
    // The listener may already have been replaced while the prompt was visible.
    if (version == protocolVersion && view.capabilities.deviceOnly) return true;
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
    if (!online || _disposed || _paused) return;
    // A foreground-only host has no other writers or idle work.
    if (embedded && !working && view?.hasDiscovery() != true) return;
    final pairing =
        view?.hasHosts() == true &&
        (view!.hosts.secondsLeft > 0 || view!.hosts.checkingAddress.isNotEmpty);
    final exchanging =
        view?.hosts.collaboration.entries.any(
          (row) => const {
            DeliveryPhase.QUEUED,
            DeliveryPhase.EXECUTING,
            DeliveryPhase.AUTHORIZED,
            DeliveryPhase.WITHDRAWING,
          }.contains(row.phase),
        ) ??
        false;
    final delay = working
        ? const Duration(milliseconds: 320)
        : view?.hasDiscovery() == true || pairing || exchanging
        ? const Duration(seconds: 1)
        : const Duration(seconds: 4);
    _timer = Timer(delay, () => refresh());
  }

  void _update(Reply reply) {
    if (reply.error.isNotEmpty) {
      error = reply.error;
    } else if (reply.hasSnapshot()) {
      if (requireDeviceOnly &&
          !embedded &&
          !reply.snapshot.capabilities.deviceOnly) {
        online = false;
        _legacyVersion = reply.version;
        error = '旧版本机服务可能上传任务。请先升级 Harness。';
        return;
      }
      _legacyVersion = null;
      view = reply.snapshot;
      _selected = task?.row.id ?? 0;
      online = true;
      _stopped = false;
      if (_uncertain) {
        error = '已刷新本机数据。请核对离开前的操作，未自动重发。';
        _uncertain = false;
      }
    } else if (reply.stopping) {
      online = false;
      _stopped = embedded;
    }
  }

  void _applyDeviceProfile(DeviceProfile profile) {
    final current = view;
    if (_disposed ||
        current == null ||
        !current.hasDevice() ||
        profile.id != current.device.id ||
        profile.revision <= current.device.revision) {
      return;
    }
    view = current.deepCopy()..device = profile.deepCopy();
    _notify();
  }

  /// The primary client probes first. Only a missing listener permits one
  /// launch. Repeated probes are read-only, even if a previous command failed.
  Future<void> connect({bool upgrade = false, bool restart = false}) async {
    if (_disposed || _paused || connecting || sending || online) return;
    if (_stopped && !restart) return;
    if (restart && (!embedded || !_stopped)) return;
    if (upgrade && !legacy) return;
    final generation = ++_generation;
    _timer?.cancel();
    connecting = true;
    error = '';
    _notify();
    try {
      if (restart) {
        // The platform may finish the restart while Dart is suspended.
        // A later foreground must probe, even if this reply was discarded.
        _stopped = false;
        await transport.start();
      }
      if (upgrade && !await _stopIdleLegacy()) return;
      if (!_current(generation)) return;
      _legacyVersion = null;
      var launched = false;
      for (var attempt = 0; ; attempt++) {
        if (!_current(generation)) return;
        try {
          final result = await transport.request(_sync(_selected, offset));
          if (!_current(generation)) return;
          if (requireDeviceOnly &&
              !embedded &&
              result.hasSnapshot() &&
              !result.snapshot.capabilities.deviceOnly) {
            throw LegacyHarness(result.version);
          }
          _update(result);
          break;
        } on TimeoutException {
          // Binding to a foreground service can span the first IPC timeout.
          // Repeat only the read-only probe in this foreground generation.
          if (!embedded || !_current(generation) || attempt >= 2) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 200));
        } on LegacyHarness {
          if (!upgrade || attempt >= 20 || launched) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 150));
        } on HarnessUnavailable {
          if (!_current(generation) || embedded || attempt >= 200) rethrow;
          if (!launched) {
            launched = true;
            await transport.start();
          }
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
      }
    } on HarnessStopped {
      if (!_current(generation)) return;
      _stopped = true;
      _uncertain = false;
    } on WorkspaceUnavailable {
      if (!_current(generation)) return;
      _stopped = restart;
      error = '本机工作区可能正在使用或暂时无法打开。请稍后重试，或检查设备可用空间。';
    } on HarnessInactive {
      if (!_current(generation)) return;
      pause();
    } on LegacyHarness catch (old) {
      if (!_current(generation)) return;
      if (embedded) {
        error = '应用与本机服务版本不匹配，请检查安装包。';
      } else {
        _legacyVersion = old.version;
        error = '检测到旧版本机服务。升级后可继续使用已有成员和任务记录。';
      }
    } on FormatException {
      if (!_current(generation)) return;
      _legacyVersion = null;
      error = '无法识别本机服务的回执。请检查版本。';
    } catch (_) {
      if (!_current(generation)) return;
      online = false;
      _legacyVersion = null;
      error = '无法连接本机服务。请检查安装包、本机数据目录权限或磁盘空间。';
    } finally {
      if (_current(generation)) {
        connecting = false;
        _notify();
        _poll();
      }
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
      if (!_current(generation)) return;
      _update(reply);
      if (page != null && reply.error.isEmpty) offset = page;
    } catch (_) {
      if (!_current(generation)) return;
      online = false;
      error = '与本机服务断开。重新连接后可核对任务状态。';
    } finally {
      if (_current(generation)) {
        _notify();
        _poll();
      }
    }
  }

  /// Use the dialog's original change token, even if a newer roster has
  /// arrived. An approval may never transfer to the next applicant.
  Future<bool> manageHosts(
    HostDirectory displayed,
    HostAction action, {
    String? hostId,
    String? invitation,
    String? address,
  }) => submit(
    Operation.MANAGE_HOSTS,
    hosts: HostControl(
      action: action,
      expectedChange: displayed.change,
      hostId: hostId,
      invitation: invitation,
      address: address,
    ),
  );

  /// Only addresses and revisions from the displayed directory can be
  /// submitted. No paths, credentials or local profile instructions.
  Future<bool> collaborate(
    HostDirectory displayed,
    CollaborationAction action, {
    AgentCard? agent,
    AgentCard? origin,
    AgentCard? target,
    String? text,
    Delivery? delivery,
  }) {
    if (!displayed.hasCollaboration() ||
        view?.hosts.hasCollaboration() != true) {
      return Future.value(false);
    }
    return submit(
      Operation.MANAGE_HOSTS,
      hosts: HostControl(
        action: HostAction.COLLABORATE,
        expectedChange: displayed.change,
        collaboration: CollaborationControl(
          action: action,
          slot: agent?.slot,
          origin: origin?.address,
          target: target?.address,
          text: text,
          id: delivery?.id,
          revision: action == CollaborationAction.READ_DELIVERY
              ? null
              : delivery?.revision,
        ),
      ),
    );
  }

  /// Full text and private drafts are not part of ordinary sync replies.
  Future<DeliveryDetail?> readDelivery(
    HostDirectory displayed,
    Delivery delivery,
  ) async {
    final ok = await collaborate(
      displayed,
      CollaborationAction.READ_DELIVERY,
      delivery: delivery,
    );
    if (!ok) return null;
    final detail = view?.hosts.collaboration.detail;
    return detail?.delivery.id == delivery.id && delivery.id.isNotEmpty
        ? detail
        : null;
  }

  /// The caller supplies the version it actually displayed. An intervening
  /// refresh must never retarget an approval, revision or acceptance.
  Future<bool> submit(
    Operation op, {
    Task? target,
    Member? member,
    Team? team,
    String? text,
    List<int> modelBookmark = const [],
    List<String>? paths,
    String? expectedActivity,
    bool requestInput = false,
    TaskTools? tools,
    String? expectedRecipient,
    UiEvent? uiEvent,
    DeviceProfile? device,
    HostControl? hosts,
    InferenceRunLimits? executionLimits,
    InferenceQueueControl? queueControl,
  }) async {
    if (modelBookmark.isNotEmpty &&
        (op != Operation.IMPORT_MODEL ||
            text == null ||
            text.isEmpty ||
            modelBookmark.length > 16 * 1024)) {
      throw ArgumentError('模型授权无效，请重新选择 GGUF 文件。');
    }
    if (!online || sending || _disposed) return false;
    if (op == Operation.MANAGE_HOSTS &&
        (view?.hasHosts() != true ||
            hosts == null ||
            hosts.expectedChange.isEmpty)) {
      return false;
    }
    final generation = ++_generation;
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
      hosts: hosts,
      executionLimits: executionLimits,
      queueControl: queueControl,
      draftVersion: target?.drafts.lastOrNull?.version,
      member: member,
      team: op == Operation.START && team != null
          ? Team(id: team.id, revision: team.revision)
          : team,
      text: text,
      modelBookmark: modelBookmark.isEmpty ? null : modelBookmark,
      paths: paths,
      expectedActivity: expectedActivity,
      requestInput: requestInput,
      tools: tools,
      expectedRecipient: expectedRecipient,
      uiEvent: uiEvent,
      continueFrom: op == Operation.START ? target?.row.id : null,
      offset: offset,
    );
    try {
      final reply = await transport.request(command);
      if (!_current(generation)) return false;
      _update(reply);
      if (reply.error.isEmpty && op == Operation.START) {
        offset = 0;
        lastStartQueued = reply.snapshot.inferenceQueue.rows.any(
          (r) => r.id == command.commandId && r.taskId == 0,
        );
      }
      return reply.error.isEmpty;
    } catch (_) {
      if (!_current(generation)) return false;
      online = false;
      _uncertain = embedded;
      error = '没有收到操作回执。请重新连接并核对结果，操作不会自动重发。';
      return false;
    } finally {
      if (_current(generation)) {
        sending = false;
        _notify();
        _poll();
      }
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (embedded) (transport as ForegroundTransport).pauseSync();
    _timer?.cancel();
    unawaited(_deviceProfileSubscription?.cancel());
    unawaited(_changes.close());
  }
}
