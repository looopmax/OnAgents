import 'dart:math';

import 'generated/local.pb.dart';
import 'transport.dart';

class DeviceModelFailure implements Exception {
  const DeviceModelFailure(this.message);
  final String message;
}

/// Poll a local receipt. A timeout is ambiguous, so never repeat the action.
class DeviceModels {
  DeviceModels(this.transport, this.owner, AccountDevice peer)
    : deviceId = peer.id,
      hostId = peer.hostId;
  final LocalTransport transport;
  final String owner, deviceId, hostId;
  final _random = Random.secure();
  static final _key = RegExp(r'^[a-zA-Z0-9_-]{1,64}$');
  static const _invalid = DeviceModelFailure('设备身份或状态已变化，请重新打开设备。');
  static final mutations = {
    ModelAction.MODEL_INSTALL,
    ModelAction.MODEL_USE_LOCAL,
    ModelAction.MODEL_USE_API,
    ModelAction.MODEL_STOP,
  };

  Future<ModelReport> perform(
    ModelAction action, {
    ModelAction scope = ModelAction.MODEL_NONE,
    ModelReport? previous,
    bool confirmed = false,
    bool Function()? active,
  }) async {
    final change = mutations.contains(action);
    final review =
        action == ModelAction.MODEL_ALLOW && mutations.contains(scope);
    final local = {
      ModelAction.MODEL_ACCESS,
      ModelAction.MODEL_ALLOW,
      ModelAction.MODEL_REVOKE,
    }.contains(action);
    if (!_key.hasMatch(owner) ||
        !_key.hasMatch(deviceId) ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(hostId) ||
        (!local && !change && action != ModelAction.MODEL_READ) ||
        (action == ModelAction.MODEL_ALLOW
            ? (scope != ModelAction.MODEL_READ && !mutations.contains(scope))
            : scope != ModelAction.MODEL_NONE) ||
        confirmed != (action == ModelAction.MODEL_ALLOW || change) ||
        (review &&
            (previous == null || !previous.token.startsWith('review-'))) ||
        (change &&
            (previous == null ||
                previous.scope != action ||
                previous.state != ModelState.MODEL_ALLOWED ||
                !_key.hasMatch(previous.token) ||
                previous.seconds == 0))) {
      throw _invalid;
    }
    var receipt = '';
    final elapsed = Stopwatch()..start();
    while (true) {
      if (active?.call() == false) throw _invalid;
      final id = List.generate(
        16,
        (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      final poll = receipt.isNotEmpty;
      final reply = await transport.request(
        Command(
          version: protocolVersion,
          operation: Operation.DEVICE_MODELS,
          commandId: id,
          deviceModels: ModelCommand(
            owner: owner,
            deviceId: deviceId,
            hostId: hostId,
            action: poll ? ModelAction.MODEL_POLL : action,
            requestId: receipt,
            scope: poll ? ModelAction.MODEL_NONE : scope,
            confirmed: !poll && confirmed,
            token: !poll && (change || review) ? previous!.token : '',
          ),
        ),
      );
      if (reply.error.isNotEmpty) throw DeviceModelFailure(reply.error);
      final report = reply.deviceModels;
      if (reply.version != protocolVersion ||
          !reply.hasDeviceModels() ||
          report.state == ModelState.MODEL_UNKNOWN ||
          report.requestId !=
              (local
                  ? ''
                  : poll
                  ? receipt
                  : id) ||
          report.seconds > 300 ||
          report.received > report.size) {
        throw _invalid;
      }
      if (report.state != ModelState.MODEL_PENDING) {
        if (report.state == ModelState.MODEL_ALLOWED) {
          if (change ||
              (local
                  ? !report.token.startsWith('review-')
                  : !_key.hasMatch(report.token))) {
            throw _invalid;
          }
          final seconds =
              report.seconds - ((elapsed.elapsedMilliseconds + 999) ~/ 1000);
          if (seconds <= 0 && report.scope != ModelAction.MODEL_NONE) {
            return ModelReport(state: ModelState.MODEL_EXPIRED);
          }
          report.seconds = max(seconds, 0);
        }
        return report;
      }
      if (local) throw _invalid;
      if (elapsed.elapsed.inSeconds >= 30) {
        return ModelReport(state: ModelState.MODEL_EXPIRED);
      }
      receipt = report.requestId;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
  }
}
