import 'dart:math';

import 'device_naming.dart';
import 'generated/local.pb.dart';
import 'transport.dart';

class HarnessFailure implements Exception {
  const HarnessFailure(this.message);
  final String message;
}

/// One device and one immutable certificate. A write is sent once. All
/// subsequent requests read a local receipt, even if a peer goes offline.
class HarnessManager {
  HarnessManager(this.transport, this.owner, {AccountDevice? peer})
    : deviceId = peer?.id ?? '',
      hostId = peer?.hostId ?? '',
      remote = peer != null;

  final LocalTransport transport;
  final String owner, deviceId, hostId;
  final bool remote;
  final _random = Random.secure();
  static final _key = RegExp(r'^[a-zA-Z0-9_-]{1,64}$');
  static const _invalid = HarnessFailure('未能确认设备操作，请刷新并检查服务版本。');
  static const _access = {
    HarnessAction.HARNESS_ACCESS,
    HarnessAction.HARNESS_GRANT,
    HarnessAction.HARNESS_REVOKE,
  };

  Future<HarnessDirectory> perform(
    HarnessAction action, {
    HarnessDirectory? previous,
    String harnessId = '',
    String agentId = '',
    String name = '',
    bool Function()? active,
  }) async {
    final read = action == HarnessAction.HARNESS_LIST;
    final access = _access.contains(action);
    final probe =
        action == HarnessAction.HARNESS_PROBE ||
        action == HarnessAction.HARNESS_MOUNT;
    final write = !access && !read;
    if (!_key.hasMatch(owner) ||
        (remote &&
            (!_key.hasMatch(deviceId) ||
                !RegExp(r'^[0-9a-f]{64}$').hasMatch(hostId))) ||
        action == HarnessAction.HARNESS_POLL ||
        action == HarnessAction.HARNESS_UNSPECIFIED ||
        (access && !remote) ||
        (probe && remote) ||
        (write &&
            (previous == null ||
                previous.state != HarnessState.HARNESS_READY ||
                previous.revision == 0 ||
                (remote
                    ? !_key.hasMatch(previous.grant)
                    : previous.grant.isNotEmpty))) ||
        (!write &&
            (harnessId.isNotEmpty || agentId.isNotEmpty || name.isNotEmpty)) ||
        (name.isNotEmpty && !DeviceNaming.validName(name))) {
      throw _invalid;
    }
    final watch = Stopwatch()..start();
    var receipt = '';
    while (true) {
      if (active != null && !active()) throw _invalid;
      final poll = receipt.isNotEmpty;
      final id = List.generate(
        16,
        (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      final reply = await transport.request(
        Command(
          version: protocolVersion,
          operation: Operation.MANAGE_HARNESSES,
          commandId: id,
          harness: HarnessCommand(
            owner: owner,
            deviceId: deviceId,
            hostId: hostId,
            action: poll ? HarnessAction.HARNESS_POLL : action,
            requestId: poll ? receipt : null,
            revision: !poll && write ? previous!.revision : null,
            grant: !poll && write && remote ? previous!.grant : null,
            agentId: !poll && agentId.isNotEmpty ? agentId : null,
            harnessId: !poll && harnessId.isNotEmpty ? harnessId : null,
            name: !poll && name.isNotEmpty ? name : null,
          ),
        ),
      );
      if (reply.error.isNotEmpty) throw HarnessFailure(reply.error);
      final r = reply.harness;
      final pending = r.state == HarnessState.HARNESS_PENDING;
      final expected = poll
          ? receipt
          : pending || (remote && !access)
          ? id
          : '';
      if (reply.version != protocolVersion ||
          !reply.hasHarness() ||
          r.state == HarnessState.HARNESS_UNKNOWN ||
          (r.requestId != expected &&
              !(poll &&
                  !remote &&
                  r.state == HarnessState.HARNESS_EXPIRED &&
                  r.requestId.isEmpty)) ||
          (pending && (access || (!remote && !probe))) ||
          (remote && r.installable.isNotEmpty) ||
          r.seconds > 300) {
        throw _invalid;
      }
      if (r.state == HarnessState.HARNESS_READY) {
        if (access) {
          if (r.revision != 0 ||
              r.entries.isNotEmpty ||
              r.agents.isNotEmpty ||
              r.grant.isNotEmpty) {
            throw _invalid;
          }
        } else {
          final entries = r.entries.map((e) => e.id).toSet();
          if (r.revision == 0 ||
              !entries.contains('onagents') ||
              entries.length != r.entries.length ||
              entries.length > 8 ||
              r.entries.any(
                (e) =>
                    !_key.hasMatch(e.id) ||
                    !e.hasService() ||
                    !const {1, 2}.contains(e.service.protocolVersion),
              ) ||
              r.agents.length > 64 ||
              r.agents.map((a) => a.id).toSet().length != r.agents.length ||
              r.agents.any(
                (a) =>
                    !_key.hasMatch(a.id) ||
                    !entries.contains(a.harnessId) ||
                    !DeviceNaming.validName(a.name) ||
                    (remote && !a.listed),
              ) ||
              (remote
                  ? (!_key.hasMatch(r.grant) ||
                        r.seconds == 0 ||
                        (write && r.grant != previous!.grant))
                  : (r.grant.isNotEmpty || r.seconds != 0))) {
            throw _invalid;
          }
          if (remote) {
            // Deduct round trip time. Never extend access while awaiting an answer.
            final elapsed = (watch.elapsedMilliseconds + 999) ~/ 1000;
            if (r.seconds <= elapsed) {
              return HarnessDirectory(state: HarnessState.HARNESS_EXPIRED);
            }
            r.seconds -= elapsed;
          }
        }
      } else if (r.entries.isNotEmpty ||
          r.agents.isNotEmpty ||
          r.grant.isNotEmpty ||
          r.installable.isNotEmpty ||
          r.seconds != 0) {
        throw _invalid;
      }
      if (!pending) return r;
      receipt = r.requestId;
      if (watch.elapsed >= const Duration(seconds: 30)) {
        throw const HarnessFailure('未收到设备回执，请刷新核对结果。');
      }
      await Future<void>.delayed(
        Duration(milliseconds: watch.elapsed.inSeconds < 2 ? 180 : 550),
      );
    }
  }
}
