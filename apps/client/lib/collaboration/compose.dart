import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'status.dart';

Future<void> composeDirect(
  BuildContext context,
  LocalSession session,
  HostDirectory directory,
  AgentCard target, {
  String? origin,
}) => panel<void>(
  context,
  '发起协作',
  _Compose(session, directory, target, origin),
  width: 540,
);

class _Compose extends StatefulWidget {
  const _Compose(this.session, this.original, this.target, this.from);
  final String? from;
  final LocalSession session;
  final HostDirectory original;
  final AgentCard target;
  @override
  State<_Compose> createState() => _ComposeState();
}

/// Keep the exact recipient and sender from the opened dialog. A live
/// directory refresh may retire an address, never silently replace it.
class _ComposeState extends State<_Compose> {
  late final origins = widget.original.collaboration.local
      .where((m) => m.address.isNotEmpty)
      .toList();
  late AgentCard origin = origins.firstWhere(
    (a) => a.address == widget.from,
    orElse: () => origins.first,
  );
  final message = TextEditingController();
  bool work = false;
  bool sending = false;
  String? error;
  @override
  void dispose() {
    message.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (sending) return;
    setState(() {
      sending = true;
      error = null;
    });
    final success = await widget.session.collaborate(
      widget.original,
      work ? Direct.REQUEST_WORK : Direct.SEND_NOTE,
      origin: origin,
      target: widget.target,
      text: message.text.trim(),
    );
    if (!mounted) return;
    if (success) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      sending = false;
      error = widget.session.error.isEmpty
          ? '未发送，请检查设备连接后重试。'
          : widget.session.error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.target;
    final host = widget.original.peers.firstWhere((h) => h.hostId == m.hostId);
    final n = utf8.encode(message.text.trim()).length;
    final tooLong = n > 4096 || message.text.trim().runes.length > 1500;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Avatar(m.avatar, size: 47),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.name, style: type(18, weight: FontWeight.w700)),
                  Text(
                    '${host.name} · ${host.platform}',
                    style: type(14, color: body),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          '设备  ${shortId(host.hostId)}\n智能体  ${shortId(m.address)}',
          style: type(12, color: subtle, height: 1.7),
        ),
        const SizedBox(height: 20),
        if (origins.length > 1)
          FormBlock(
            '用哪位智能体发送',
            DropdownButtonFormField<AgentCard>(
              isExpanded: true,
              initialValue: origin,
              items: [
                for (final a in origins)
                  DropdownMenuItem(
                    value: a,
                    child: Text(
                      '${a.name} · ${a.group.isEmpty ? "本机" : a.group}',
                      overflow: TextOverflow.ellipsis,
                      style: type(14),
                    ),
                  ),
              ],
              onChanged: sending
                  ? null
                  : (m) {
                      if (m != null) setState(() => origin = m);
                    },
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(
              '发件人  ${origin.name} · 本机',
              style: type(14, weight: FontWeight.w600),
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final mode in [false, true])
              ChoiceChip(
                label: Text(mode ? '请求处理' : '仅发消息'),
                selected: work == mode,
                onSelected: sending ? null : (_) => setState(() => work = mode),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          work
              ? host.modelReady
                    ? '对方需确认执行。在对方同意回传后，你才能看到结果。'
                    : '对方模型暂未就绪。请求可以先送达，安装模型并确认后才能执行。'
              : '仅发送文字，不会启动对方的模型。',
          style: type(13, color: subtle, height: 1.6),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('direct-message'),
          controller: message,
          minLines: 3,
          maxLines: 7,
          maxLength: 1500,
          enabled: !sending,
          onChanged: (_) => setState(() => error = null),
          decoration: InputDecoration(
            hintText: work ? '希望对方处理什么？' : '给 ${m.name} 留言…',
            errorText: tooLong ? '最多 1,500 字且不超过 4 KiB。' : null,
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(error!, style: type(13, color: danger)),
          ),
        const SizedBox(height: 6),
        FilledButton.icon(
          onPressed: n == 0 || tooLong || sending ? null : submit,
          icon: const Icon(LucideIcons.send, size: 16),
          label: Text(work ? '发送请求' : '发送消息'),
        ),
        const SizedBox(height: 12),
        Text(
          '两台设备直接传输。24 小时内断线会重试，已送达的内容无法远程删除。',
          style: type(12, color: subtle),
        ),
      ],
    );
  }
}
