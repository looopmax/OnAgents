import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'agents.dart';
import 'detail.dart';
import 'status.dart';

/// The Host is the single source of truth. Only a filter survives an update.
class CollaborationDesk extends StatefulWidget {
  const CollaborationDesk(this.session, {super.key, required this.create});
  final LocalSession session;
  final VoidCallback create;
  @override
  State<CollaborationDesk> createState() => _DeskState();
}

class _DeskState extends State<CollaborationDesk> {
  int filter = 0;
  LocalSession get session => widget.session;
  @override
  Widget build(BuildContext context) {
    final d = session.view!.hosts;
    final hub = d.collaboration;
    final open = hub.local.where((m) => m.address.isNotEmpty).length;
    final pending = hub.entries.where((m) => m.needsMe).length;
    final items = hub.entries
        .where(
          (m) => switch (filter) {
            1 => m.needsMe,
            2 => m.outgoing,
            _ => true,
          },
        )
        .toList();
    final agents = Agents(session, create: widget.create);
    final history = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text('往来记录', style: type(18, weight: FontWeight.w700)),
            Wrap(
              spacing: 3,
              children: [
                for (final (index, name) in ['全部', '待处理', '我发起的'].indexed)
                  TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      backgroundColor: filter == index
                          ? tint
                          : Colors.transparent,
                      foregroundColor: filter == index ? forest : subtle,
                      minimumSize: const Size(38, 34),
                      textStyle: type(13, weight: FontWeight.w500),
                    ),
                    onPressed: () => setState(() => filter = index),
                    child: Text(
                      index == 1 && pending > 0 ? '$name  $pending' : name,
                    ),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (items.isEmpty)
          Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 22),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: line),
            ),
            child: Column(
              children: [
                const Icon(LucideIcons.inbox, size: 28, color: teal),
                const SizedBox(height: 12),
                Text(
                  filter == 1
                      ? '没有待处理的请求'
                      : filter == 2
                      ? '还没有发起过协作'
                      : '还没有往来记录',
                  style: type(15, weight: FontWeight.w600),
                ),
                if (filter == 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    '消息、任务请求和结果会显示在这里。',
                    textAlign: TextAlign.center,
                    style: type(13, color: subtle),
                  ),
                ],
              ],
            ),
          ),
        for (final row in items) ...[
          const Divider(),
          _DeliveryRow(
            row,
            select: session.sending
                ? null
                : () => inspectDelivery(context, session, row),
          ),
        ],
        if (items.isNotEmpty) ...[
          const Divider(),
          const SizedBox(height: 14),
          Text('本机最多保留 7 天的协作记录。', style: type(12, color: subtle)),
        ],
      ],
    );
    final description = d.paused
        ? '连接已暂停，恢复后才能继续收发。'
        : open == 0
        ? '选择本机智能体，和其他设备上的伙伴开始协作。'
        : hub.connected
        ? '消息在两台设备间直达。每次执行和回传都由接收方确认。'
        : '正在连接管理设备，未送达的消息会保存在本机。';
    return SingleChildScrollView(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1150),
          child: LayoutBuilder(
            builder: (context, c) {
              final wide = c.maxWidth >= 827;
              final pad = c.maxWidth < 580
                  ? 17.0
                  : wide
                  ? 36.0
                  : 25.0;
              return Padding(
                padding: EdgeInsets.fromLTRB(pad, wide ? 32 : 20, pad, 42),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Banner(
                      title: open == 0
                          ? '连接你的智能体'
                          : d.paused
                          ? '协作已暂停'
                          : pending > 0
                          ? '$pending 项请求等你处理'
                          : hub.peers.isEmpty
                          ? '等待伙伴上线'
                          : '${hub.peers.length} 位伙伴可联系',
                      description: description,
                    ),
                    if (hub.notice.isNotEmpty || d.notice.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          hub.notice.isNotEmpty ? hub.notice : d.notice,
                          style: type(13, color: amber),
                        ),
                      ),
                    SizedBox(height: wide ? 30 : 18),
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: history),
                          const SizedBox(width: 30),
                          Container(
                            width: c.maxWidth >= 990 ? 302 : 265,
                            padding: const EdgeInsets.fromLTRB(20, 13, 20, 20),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(18),
                              color: paper,
                              border: Border.all(color: line),
                            ),
                            child: agents,
                          ),
                        ],
                      )
                    else ...[
                      agents,
                      const SizedBox(height: 23),
                      history,
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.title, required this.description});
  final String title, description;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final art = c.maxWidth >= 558;
      final artWidth = (c.maxWidth * .43).clamp(242.0, 364.0);
      return ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: ColoredBox(
          color: const Color(0xffeaf3e8),
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              if (art) ...[
                SizedBox(height: artWidth / RouteArt.ratio),
                Positioned(
                  top: 0,
                  bottom: 0,
                  right: 0,
                  width: artWidth,
                  child: const RouteArt(),
                ),
              ],
              Padding(
                padding: EdgeInsets.fromLTRB(
                  art ? 27 : 19,
                  art ? 27 : 19,
                  art ? artWidth : 19,
                  art ? 27 : 19,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: type(
                        art ? 24 : 20,
                        weight: FontWeight.bold,
                        color: sidebar,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      description,
                      style: type(14, color: forest, height: 1.65),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _DeliveryRow extends StatelessWidget {
  const _DeliveryRow(this.row, {required this.select});
  final Delivery row;
  final VoidCallback? select;

  @override
  Widget build(BuildContext context) => InkWell(
    key: ValueKey('delivery-${row.id}'),
    onTap: select,
    borderRadius: BorderRadius.circular(10),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: row.outgoing ? surface : tint,
            child: Icon(
              row.outgoing
                  ? LucideIcons.arrowUpRight
                  : LucideIcons.arrowDownLeft,
              size: 19,
              color: row.outgoing ? subtle : forest,
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 7,
                  runSpacing: 5,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      row.outgoing
                          ? '${row.localAgent} → ${row.peerAgent}'
                          : '${row.peerAgent} → ${row.localAgent}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: type(15, weight: FontWeight.w600),
                    ),
                    row.badge,
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  row.preview.isEmpty ? '未收到正文' : row.preview,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: type(14, color: body, height: 1.65),
                ),
                const SizedBox(height: 7),
                Text(
                  '${row.work ? "请求" : "消息"}  ·  ${row.peerName}  ·  ${timeLabel(row.createdAt)}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: type(12, color: subtle),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
