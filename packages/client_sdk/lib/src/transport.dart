import 'dart:typed_data';

import 'package:protobuf/protobuf.dart' show InvalidProtocolBufferException;

import 'generated/local.pb.dart';

/// No listener owns the endpoint. A timeout, rejected command, incompatible
/// reply or dropped connection must never trigger a second launch.
class HarnessUnavailable implements Exception {
  const HarnessUnavailable();
}

const protocolVersion = 3;

/// Only raised by a read-only probe against a known older listener.
class LegacyHarness implements Exception {
  const LegacyHarness(this.version);
  final int version;
}

abstract interface class LocalTransport {
  Future<void> start();
  Future<Reply> request(Command command);
}

/// Optional transport event for a confirmed change to this installation's
/// device profile. Consumers still validate identity and revision locally.
abstract interface class DeviceProfileChangeSource {
  Stream<DeviceProfile> get deviceProfileChanges;
}

const maxCommandBytes = 64 * 1024;
const maxReplyBytes = 1024 * 1024;

/// The only wire contract needed by IPC and future in-process bindings.
/// A transport owns its envelope, lifecycle and caller authentication.
abstract class BinaryTransport implements LocalTransport {
  Future<Uint8List> exchange(Uint8List body);

  @override
  Future<Reply> request(Command command) async {
    final bytes = command.writeToBuffer();
    if (bytes.isEmpty || bytes.length > maxCommandBytes) {
      throw const FormatException('命令长度无效。');
    }
    final data = await exchange(bytes);
    if (data.isEmpty || data.length > maxReplyBytes) {
      throw const FormatException('回执长度无效。');
    }
    final Reply reply;
    try {
      reply = Reply.fromBuffer(data);
    } on InvalidProtocolBufferException {
      throw const FormatException('无法解码回执。');
    }
    if (command.version == protocolVersion &&
        command.operation == Operation.SYNC &&
        const {1, 2}.contains(reply.version)) {
      throw LegacyHarness(reply.version);
    }
    if ((command.operation == Operation.REVIEW_TOOL) !=
            command.hasToolAccess() ||
        (command.operation == Operation.DEVICE_ATTACHMENT) !=
            command.hasAttachment()) {
      throw const FormatException('工具操作范围缺失。');
    }
    if (reply.hasToolAccess() &&
        command.toolAccess.action != AccessAction.ACCESS_REVEAL &&
        (reply.toolAccess.mediaType.isNotEmpty ||
            reply.toolAccess.content.isNotEmpty)) {
      throw const FormatException('工具预览必须单独确认显示。');
    }
    if (reply.hasAttachment() &&
        command.hasAttachment() &&
        command.attachment.action != AttachmentAction.ATTACHMENT_POLL &&
        reply.attachment.content.isNotEmpty) {
      throw const FormatException('附件必须通过轮询显式读取。');
    }
    if (reply.version != command.version) {
      throw const FormatException('请检查本机服务版本。');
    }
    // An empty success must not be interpreted as a committed decision.
    if ([
              reply.hasSnapshot(),
              reply.hasConversation(),
              reply.hasAccountLink(),
              reply.hasInspection(),
              reply.hasDeviceName(),
              reply.hasToolAccess(),
              reply.hasAttachment(),
              reply.hasHarness(),
              reply.hasArchive(),
              reply.hasDeviceModels(),
              reply.stopping,
              reply.error.isNotEmpty,
            ].where((value) => value).length !=
            1 ||
        (reply.error.isEmpty &&
            reply.hasArchive() !=
                (command.operation == Operation.ACCOUNT_BACKUP)) ||
        (reply.stopping && command.operation != Operation.STOP_HOST) ||
        (reply.error.isEmpty &&
            reply.hasAccountLink() !=
                (command.operation == Operation.ACCOUNT_LINK)) ||
        (reply.error.isEmpty &&
            reply.hasDeviceModels() !=
                (command.operation == Operation.DEVICE_MODELS)) ||
        (reply.error.isEmpty &&
            reply.hasHarness() !=
                (command.operation == Operation.MANAGE_HARNESSES)) ||
        (reply.error.isEmpty &&
            reply.hasDeviceName() !=
                (command.operation == Operation.DEVICE_NAME)) ||
        (reply.error.isEmpty &&
            reply.hasToolAccess() !=
                (command.operation == Operation.REVIEW_TOOL)) ||
        (reply.error.isEmpty &&
            reply.hasAttachment() !=
                (command.operation == Operation.DEVICE_ATTACHMENT)) ||
        (reply.error.isEmpty &&
            reply.hasInspection() !=
                (command.operation == Operation.INSPECT_HOST)) ||
        (reply.error.isEmpty &&
            reply.hasConversation() !=
                (command.operation == Operation.CONVERSATION))) {
      throw const FormatException('无法确认操作结果。');
    }
    return reply;
  }
}

/// In-process transport. The platform opens its workspace on foreground.
/// start() is reserved for an explicit restart after STOP_HOST.
abstract class ForegroundTransport extends BinaryTransport {
  /// Foreground-only network adapters can suspend polling here. Ownership
  /// of the actual native workspace stays with the platform lifecycle.
  void pauseSync() {}
  void resumeSync() {}
}

/// STOP_HOST was accepted earlier in this application process.
class HarnessStopped implements Exception {
  const HarnessStopped();
}

/// Failure opening or recovering the application-private workspace.
/// A retry must use the same directory and must never bypass the writer.
class WorkspaceUnavailable implements Exception {
  const WorkspaceUnavailable();
}

/// A background or superseded client no longer owns the workspace.
class HarnessInactive implements Exception {
  const HarnessInactive();
}
