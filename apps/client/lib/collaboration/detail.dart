import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'compose.dart';
import 'status.dart';

Future<void> inspectDelivery(
  BuildContext context,
  LocalSession session,
  Delivery row,
) async {
  final shown = session.view!.hosts;
  final detail = await session.readDelivery(shown, row);
  if (!context.mounted || detail == null) return;
  await panel<void>(
    context,
    row.work ? '协作请求' : '消息详情',
    _Detail(session, shown, detail),
    width: 575,
  );
}

class _Detail extends StatefulWidget {
  const _Detail(this.session, this.shown, this.detail);
  final LocalSession session;
  final HostDirectory shown;
  final DeliveryDetail detail;
  @override
  State<_Detail> createState() => _DetailState();
}

class _DetailState extends State<_Detail> {
  LocalSession get session => widget.session;
  Delivery get row => widget.detail.delivery;
  bool sending = false;
  String? error;

  Future<void> act(Direct action) async {
    if (sending) return;
    setState(() {
      sending = true;
      error = null;
    });
    final ok = await session.collaborate(widget.shown, action, delivery: row);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      sending = false;
      error = session.error.isEmpty ? '操作未确认，请关闭后重新查看。' : session.error;
    });
  }

  Widget textBlock(String title, String text, {bool result = false}) =>
      Container(
        padding: const EdgeInsets.all(16),
        margin: const EdgeInsets.only(top: 16),
        decoration: BoxDecoration(
          color: result ? tint : surface,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: type(
                12,
                color: result ? forest : subtle,
                weight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            SelectableText(text, style: type(15, height: 1.7)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: session.changes,
    builder: (context, _) {
      final live = session.view?.hosts;
      final record = live?.collaboration.entries
          .where((m) => m.id == row.id)
          .firstOrNull;
      final stale =
          live?.change != widget.shown.change ||
          record?.revision != row.revision;
      final enabled = session.online && !session.sending && !sending && !stale;
      final reachable = record?.reachable == true && live?.paused != true;
      final toShare = row.phase == Phase.PRIVATE_DRAFT;
      final local = widget.shown.collaboration.local
          .where((m) => m.address == row.localAddress)
          .firstOrNull;
      final peer = live?.collaboration.peers
          .where((m) => m.address == row.peerAddress)
          .firstOrNull;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                row.outgoing
                    ? '${row.localAgent} → ${row.peerAgent}'
                    : '${row.peerAgent} → ${row.localAgent}',
                style: type(17, weight: FontWeight.bold),
              ),
              row.badge,
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '对方设备  ${row.peerName} · ${shortId(row.peerId)}\n对方智能体  ${row.peerAgent} · ${shortId(row.peerAddress)}',
            style: type(12, color: subtle, height: 1.7),
          ),
          if (!row.outgoing && row.work)
            Text(
              '本机智能体  ${row.localAgent}${local != null && local.group.isNotEmpty ? " · ${local.group}" : ""} · ${shortId(row.localAddress)}',
              style: type(12, color: subtle, height: 1.7),
            ),
          if (widget.detail.text.isNotEmpty)
            textBlock(row.work ? '任务内容' : '消息', widget.detail.text),
          if (widget.detail.result.isNotEmpty)
            textBlock(
              toShare ? '本机草稿 · 仅你可见' : '结果',
              widget.detail.result,
              result: true,
            ),
          const SizedBox(height: 14),
          Text(row.hint, style: type(14, color: body, height: 1.65)),
          const SizedBox(height: 6),
          Text(
            row.pending
                ? '有效至 ${timeLabel(row.expiresAt, date: true)}'
                : '发送于 ${timeLabel(row.createdAt, date: true)}',
            style: type(12, color: subtle),
          ),
          if (stale || error != null || (row.needsMe && !reachable))
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                error ?? (stale ? '状态有变化，请关闭后重新查看。' : '等待对方重新连接并通过管理设备核验。'),
                style: type(13, color: amber),
              ),
            ),
          if (row.pending) ...[
            const SizedBox(height: 20),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              children: [
                if (row.outgoing && row.phase != Phase.WITHDRAWING)
                  OutlinedButton(
                    onPressed: enabled ? () => act(Direct.WITHDRAW) : null,
                    child: const Text('请求撤回'),
                  ),
                if (!row.outgoing) ...[
                  TextButton(
                    onPressed: enabled ? () => act(Direct.REFUSE_WORK) : null,
                    child: Text(
                      row.phase == Phase.EXECUTING
                          ? '停止并拒绝'
                          : toShare
                          ? '丢弃并拒绝'
                          : '拒绝请求',
                    ),
                  ),
                  if (row.phase == Phase.AWAITING_APPROVAL)
                    FilledButton.icon(
                      onPressed:
                          enabled &&
                              reachable &&
                              session.ready &&
                              widget.detail.text.isNotEmpty
                          ? () => act(Direct.ALLOW_RUN)
                          : null,
                      icon: const Icon(LucideIcons.play, size: 16),
                      label: Text(session.ready ? '允许本机处理' : '请先安装本机模型'),
                    ),
                  if (toShare)
                    FilledButton.icon(
                      onPressed:
                          enabled &&
                              reachable &&
                              widget.detail.result.trim().isNotEmpty
                          ? () => act(Direct.SHARE_RESULT)
                          : null,
                      icon: const Icon(LucideIcons.send, size: 16),
                      label: const Text('确认回传'),
                    ),
                ],
              ],
            ),
          ] else if (peer != null &&
              !row.outgoing &&
              live != null &&
              live.collaboration.local.any(
                (a) => a.address == row.localAddress,
              )) ...[
            const SizedBox(height: 18),
            OutlinedButton.icon(
              onPressed: enabled
                  ? () {
                      Navigator.pop(context);
                      composeDirect(
                        context,
                        session,
                        live,
                        peer,
                        origin: row.localAddress,
                      );
                    }
                  : null,
              icon: const Icon(LucideIcons.reply, size: 15),
              label: const Text('给对方发消息'),
            ),
          ],
        ],
      );
    },
  );
}
