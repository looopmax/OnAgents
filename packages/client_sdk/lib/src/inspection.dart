import 'dart:math';

import 'generated/local.pb.dart';
import 'transport.dart';

/// One owner-scoped IPC operation. The Rust adapter owns grants, delivery
/// and peer verification. Polling never sends a second network request.
class HostInspector {
  HostInspector(this.transport, this.owner);
  final LocalTransport transport;
  final String owner;
  final _random = Random.secure();

  Future<InspectionResult> perform(
    AccountDevice peer,
    InspectionAction action,
  ) async {
    final id = List.generate(
      16,
      (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final reply = await transport.request(
      Command(
        version: protocolVersion,
        operation: Operation.INSPECT_HOST,
        commandId: id,
        inspection: InspectionCommand(
          owner: owner,
          deviceId: peer.id,
          hostId: peer.hostId,
          action: action,
        ),
      ),
    );
    if (reply.error.isNotEmpty) throw InspectionFailure(reply.error);
    final info = reply.inspection;
    if (reply.version != protocolVersion ||
        !reply.hasInspection() ||
        info.deviceId != peer.id ||
        (action == InspectionAction.REQUEST_HOST_STATUS &&
            info.requestId != id) ||
        info.hasReport() != (info.state == InspectionState.INSPECTION_READY) ||
        info.shareSeconds > 300 ||
        info.freshSeconds > 40 ||
        (info.hasReport() &&
            (info.freshSeconds == 0 || info.freshSeconds > 30))) {
      throw const InspectionFailure('未能确认设备状态，请检查服务版本。');
    }
    return info;
  }
}

class InspectionFailure implements Exception {
  const InspectionFailure(this.message);
  final String message;
}
