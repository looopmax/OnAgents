import 'dart:math';

import 'generated/local.pb.dart';
import 'transport.dart';

/// A path-free Host rejection. Preserve the original FormatException contract.
class ScopedToolFailure extends FormatException {
  const ScopedToolFailure(super.message);

  @override
  String toString() => message;
}

/// A receipt-scoped client. Follow-up decisions carry no PREPARE input.
class ScopedToolClient {
  ScopedToolClient._(
    this.transport,
    this.owner,
    this.agentId,
    this.taskId,
    this.revision,
  );

  factory ScopedToolClient.forAgent(
    LocalTransport transport, {
    required String owner,
    required String agentId,
    required int revision,
  }) {
    if (owner.isEmpty || agentId.isEmpty || revision <= 0) {
      throw ArgumentError('本机智能体范围无效。');
    }
    return ScopedToolClient._(transport, owner, agentId, 0, revision);
  }

  factory ScopedToolClient.forTask(
    LocalTransport transport, {
    required int taskId,
    required int revision,
  }) {
    if (taskId <= 0 || revision <= 0) throw ArgumentError('任务范围无效。');
    return ScopedToolClient._(transport, '', '', taskId, revision);
  }

  final LocalTransport transport;
  final String owner;
  final String agentId;
  final int taskId;
  final int revision;

  bool get isTask => taskId != 0;

  Future<ToolAccessReply> prepare({
    required AccessKind kind,
    required String directory,
    required String target,
    String text = '',
    int seconds = 0,
    List<int> directoryBookmark = const [],
    List<int> fileBookmark = const [],
  }) async {
    if (fileBookmark.isNotEmpty &&
        (directoryBookmark.isNotEmpty ||
            !const {
              AccessKind.ACCESS_READ,
              AccessKind.ACCESS_COUNT,
              AccessKind.ACCESS_SORT,
            }.contains(kind))) {
      throw ArgumentError('单文件授权仅用于读取、统计或排序。');
    }
    if ((fileBookmark.isNotEmpty || directoryBookmark.isNotEmpty) &&
        (directory.isEmpty ||
            kind == AccessKind.ACCESS_WEB ||
            directoryBookmark.length > 16384 ||
            fileBookmark.length > 16384)) {
      throw ArgumentError('文件授权参数无效。');
    }
    if (kind == AccessKind.ACCESS_UNSPECIFIED ||
        target.trim().isEmpty ||
        ![0, 300].contains(seconds) ||
        (seconds == 300 && kind != AccessKind.ACCESS_READ)) {
      throw ArgumentError('操作参数无效。');
    }
    final command = Command(
      version: protocolVersion,
      operation: Operation.REVIEW_TOOL,
      toolAccess: ToolAccessCommand(
        action: AccessAction.ACCESS_PREPARE,
        kind: kind,
        directory: directory,
        target: target,
        text: text,
        seconds: seconds,
        directoryBookmark: directoryBookmark,
        fileBookmark: fileBookmark,
      ),
    );
    _scope(command.toolAccess);
    return _send(command);
  }

  Future<ToolAccessReply> list([String receipt = '']) => receipt.isEmpty
      ? _receipt(AccessAction.ACCESS_LIST, '')
      : _receipt(AccessAction.ACCESS_LIST, receipt);
  Future<ToolAccessReply> allow(String receipt) =>
      _receipt(AccessAction.ACCESS_ALLOW, receipt);
  Future<ToolAccessReply> refuse(String receipt) =>
      _receipt(AccessAction.ACCESS_REFUSE, receipt);
  Future<ToolAccessReply> cancel(String receipt) =>
      _receipt(AccessAction.ACCESS_CANCEL, receipt);
  Future<ToolAccessReply> revoke(String receipt) =>
      _receipt(AccessAction.ACCESS_REVOKE, receipt);
  Future<ToolAccessReply> reveal(String receipt) =>
      _receipt(AccessAction.ACCESS_REVEAL, receipt);
  Future<ToolAccessReply> acknowledge(String receipt) =>
      _receipt(AccessAction.ACCESS_ACKNOWLEDGE, receipt);

  Future<ToolAccessReply> _receipt(AccessAction action, String receipt) {
    if (receipt.isEmpty && action != AccessAction.ACCESS_LIST) {
      throw ArgumentError('回执编号不能为空。');
    }
    final access = ToolAccessCommand(action: action, receipt: receipt);
    _scope(access);
    return _send(
      Command(
        version: protocolVersion,
        operation: Operation.REVIEW_TOOL,
        toolAccess: access,
      ),
    );
  }

  void _scope(ToolAccessCommand access) {
    access.revision = revision;
    if (!isTask) {
      access.owner = owner;
      access.agentId = agentId;
    } else {
      access.taskId = taskId;
    }
  }

  Future<ToolAccessReply> _send(Command command) async {
    if (command.commandId.isEmpty) {
      final random = Random.secure();
      command.commandId = List.generate(
        16,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
    }
    final reply = await transport.request(command);
    if (reply.error.isNotEmpty) {
      // The Host may return platform errors. Only surface known, path-free
      // messages, including the one used by earlier directory-only Hosts.
      const safe = {
        '所选目录的访问权限已失效，请通过系统窗口重新选择。',
        '所选文件或目录的访问权限已失效，请通过系统窗口重新选择。',
        '无法访问所选目录或文件。请检查权限、文件类型和符号链接。',
        '目录或文件已变化，请重新选择并批准。',
        '找不到待操作的文件。',
        '目标名称已被占用，请检查目录及保留的副本。',
        '文本超过 32 KiB，无法在本次授权中使用。',
        '请先处理此成员或任务正在进行的操作。',
        '请先完成或撤销已有审批。',
        '成员、任务或账号已变化，请刷新后重新选择。',
        '此授权已结束，请重新申请。',
      };
      throw ScopedToolFailure(
        safe.contains(reply.error) ? reply.error : '操作未完成，请核对授权和目标后重试。',
      );
    }
    if (!reply.hasToolAccess()) throw const FormatException('工具回执缺失。');
    return reply.toolAccess;
  }
}
