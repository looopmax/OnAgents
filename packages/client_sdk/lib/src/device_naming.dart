import 'dart:math';

import 'generated/local.pb.dart';
import 'transport.dart';

/// REQUEST and SET are distinct exchanges. CHECK only reads the original
/// request's local receipt, including after a lost or delayed acknowledgement.
class DeviceNaming {
  DeviceNaming(this.transport, this.owner);

  final LocalTransport transport;
  final String owner;
  final _random = Random.secure();

  static bool validName(String value) =>
      value.isNotEmpty &&
      value == value.trim() &&
      value.runes.length <= 32 &&
      !RegExp(
        r'[\x00-\x1f\x7f-\x9f\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]',
      ).hasMatch(value);

  Future<DeviceNameResult> perform(
    AccountDevice peer,
    DeviceNameAction action, {
    String name = '',
    int revision = 0,
    String requestId = '',
    String? id,
  }) async {
    final deviceId = peer.id;
    final check = action == DeviceNameAction.CHECK_DEVICE_NAME;
    final write = action == DeviceNameAction.SET_DEVICE_NAME;
    if (owner.isEmpty ||
        deviceId.isEmpty ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(peer.hostId) ||
        (check && requestId.isEmpty) ||
        (!check && requestId.isNotEmpty) ||
        (write && (revision <= 0 || !validName(name))) ||
        (!write && (revision != 0 || name.isNotEmpty))) {
      throw const DeviceNameFailure('请重新读取设备名称。');
    }
    final commandId =
        id ??
        List.generate(
          16,
          (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
    final expected = check ? requestId : commandId;
    if (commandId.isEmpty || (check && commandId == requestId)) {
      throw const DeviceNameFailure('请求编号无效。');
    }
    final reply = await transport.request(
      Command(
        version: protocolVersion,
        operation: Operation.DEVICE_NAME,
        commandId: commandId,
        deviceName: DeviceNameCommand(
          owner: owner,
          deviceId: deviceId,
          hostId: peer.hostId,
          action: action,
          revision: revision,
          name: name,
          requestId: requestId,
        ),
      ),
    );
    final result = reply.deviceName;
    final profile =
        result.state == DeviceNameState.NAME_READY ||
        result.state == DeviceNameState.NAME_CONFLICT;
    if (reply.version != protocolVersion ||
        reply.error.isNotEmpty ||
        !reply.hasDeviceName() ||
        result.deviceId != deviceId ||
        result.requestId != expected ||
        result.state == DeviceNameState.NAME_UNKNOWN ||
        (profile && (result.revision == 0 || !validName(result.name))) ||
        (!profile && (result.revision != 0 || result.name.isNotEmpty))) {
      throw const DeviceNameFailure('未能确认设备名称，请重新读取。');
    }
    return result;
  }
}

class DeviceNameFailure implements Exception {
  const DeviceNameFailure(this.message);
  final String message;
}
