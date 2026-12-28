import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

typedef Phase = DeliveryPhase;
typedef Direct = CollaborationAction;

String shortId(String id) => RegExp(
  r'.{1,4}',
).allMatches(id.toUpperCase()).take(4).map((part) => part.group(0)).join(' ');

String timeLabel(int seconds, {bool date = false}) {
  final time = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  final now = DateTime.now();
  final clock =
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  return !date && DateUtils.isSameDay(time, now)
      ? clock
      : '${time.month} 月 ${time.day} 日  $clock';
}

extension DeliveryStatus on Delivery {
  bool get needsMe =>
      !outgoing &&
      (phase == Phase.AWAITING_APPROVAL || phase == Phase.PRIVATE_DRAFT);
  bool get pending => const {
    Phase.QUEUED,
    Phase.AWAITING_APPROVAL,
    Phase.AUTHORIZED,
    Phase.EXECUTING,
    Phase.PRIVATE_DRAFT,
    Phase.WITHDRAWING,
  }.contains(phase);

  String get label => switch (phase) {
    Phase.QUEUED => '待送达',
    Phase.DELIVERED => '已送达',
    Phase.AWAITING_APPROVAL => outgoing ? '等对方确认' : '待确认',
    Phase.AUTHORIZED => '已排队',
    Phase.EXECUTING => '处理中',
    Phase.PRIVATE_DRAFT => outgoing ? '等对方回传' : '待回传',
    Phase.SHARED => outgoing ? '已收到结果' : '已允许回传',
    Phase.REFUSED => '已拒绝',
    Phase.WITHDRAWING => '撤回中',
    Phase.WITHDRAWN => '已撤回',
    Phase.RUN_FAILED => '已中断',
    Phase.EXPIRED => '已过期',
    Phase.INVALIDATED => '已失效',
    _ => '状态未知',
  };

  String get hint => switch (phase) {
    Phase.QUEUED => '消息已保存在本机。双方在线并通过成员核验后会自动重试。',
    Phase.DELIVERED => '消息已存入对方设备，没有启动模型。',
    Phase.AWAITING_APPROVAL =>
      outgoing
          ? '对方确认后才能开始处理。'
          : '确认后仅使用本机模型处理这段文字，不读取文件或会话。生成的草稿要经你查看并确认后才能回传。',
    Phase.AUTHORIZED => '已确认，等待双方在线并且执行设备空闲。',
    Phase.EXECUTING => outgoing ? '对方正在处理。' : '本机模型正在处理，完成后请查看草稿。',
    Phase.PRIVATE_DRAFT =>
      outgoing ? '对方已生成草稿，尚未分享。' : '草稿仅在本机可见。请核对内容，确保没有私密信息。回传后无法收回。',
    Phase.SHARED => outgoing ? '对方已确认分享这份结果。' : '已允许对方获取结果。若对方离线，将在有效期内重连时取回。',
    Phase.REFUSED => '执行设备已拒绝这项请求，未回传草稿。',
    Phase.WITHDRAWING => '等待对方确认撤回。在此之前，对方可能仍在处理。',
    Phase.WITHDRAWN => '对方已确认撤回，已经送达的文字可能仍保存在对方设备上。',
    Phase.RUN_FAILED => '任务未能完成。为避免重复执行，不会自动重跑。',
    Phase.EXPIRED => '已超过 24 小时，双方停止同步。无法由此判断对方是否收到过请求。',
    Phase.INVALIDATED => '成员或智能体已变更。此项协作不再继续。',
    _ => '请升级应用后再查看。',
  };

  Widget get badge {
    final attention =
        needsMe || phase == Phase.RUN_FAILED || phase == Phase.INVALIDATED;
    final done = phase == Phase.DELIVERED || phase == Phase.SHARED;
    return Label(
      label,
      fg: attention
          ? amber
          : done
          ? forest
          : subtle,
      bg: attention
          ? const Color(0xffffefd8)
          : done
          ? tint
          : surface,
    );
  }
}

String collaborationCaption(HostDirectory d) {
  final hub = d.collaboration;
  final pending = hub.entries.where((row) => row.needsMe).length;
  if (pending > 0) return '$pending 项待处理';
  if (d.paused) return '连接已暂停';
  if (hub.activeId.isNotEmpty) return '正在本机处理';
  if (hub.local.every((m) => m.address.isEmpty)) return '选择要开放的智能体';
  if (!hub.connected) return '等待管理设备';
  return '${hub.peers.length} 位智能体可联系';
}
