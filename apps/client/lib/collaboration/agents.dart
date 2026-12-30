import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'compose.dart';
import 'status.dart';

Future<void> manageAgents(
  BuildContext context,
  LocalSession session,
) => panel<void>(
  context,
  '开放本机智能体',
  StreamBuilder<void>(
    stream: session.changes,
    builder: (context, _) {
      final d = session.view!.hosts;
      final count = d.collaboration.local
          .where((a) => a.address.isNotEmpty)
          .length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '已开放 $count / 4',
            style: type(14, weight: FontWeight.w700, color: forest),
          ),
          const SizedBox(height: 8),
          Text(
            '仅列出跟随设备默认模型、名称不超过 24 个字的智能体。开放后，空间内的协作设备会收到名称、头像、局域网地址和设备证书。每项任务仍需你允许执行、确认回传。',
            style: type(13, color: body, height: 1.65),
          ),
          if (session.error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(session.error, style: type(13, color: danger)),
            ),
          if (d.paused)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text('连接已暂停，恢复后可开放新的智能体。', style: type(13, color: amber)),
            ),
          const SizedBox(height: 14),
          for (final card in d.collaboration.local) ...[
            const Divider(),
            _AgentTile(
              card,
              subtitle: card.group.isEmpty ? '本机成员' : card.group,
              action: TextButton(
                key: ValueKey('publish-${card.slot}'),
                onPressed:
                    !session.online ||
                        session.sending ||
                        (card.address.isEmpty && (d.paused || count == 4))
                    ? null
                    : () async {
                        final closing = card.address.isNotEmpty;
                        if (closing &&
                            !await confirm(
                              context,
                              '停止开放「${card.name}」？',
                              '这位智能体与配对设备之间未完成的任务会失效。重新开放后将使用新地址。已送达的内容无法收回。',
                              '停止开放',
                            )) {
                          return;
                        }
                        await session.collaborate(
                          d,
                          closing ? Direct.HIDE_AGENT : Direct.PUBLISH_AGENT,
                          agent: card,
                        );
                      },
                child: Text(card.address.isEmpty ? '开放' : '停止开放'),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            '修改名字、头像或职责会停止开放，与配对设备之间未完成的任务会失效。',
            style: type(12, color: subtle, height: 1.65),
          ),
        ],
      );
    },
  ),
  width: 490,
);

class Agents extends StatelessWidget {
  const Agents(this.session, {super.key, required this.create});
  final LocalSession session;
  final VoidCallback create;

  Future<void> _search(
    BuildContext context,
    HostDirectory directory,
    List<AgentCard> peers,
    Map<String, LinkedHost> hosts,
  ) async {
    var query = '';
    final selected = await panel<AgentCard>(
      context,
      '查找智能体',
      StatefulBuilder(
        builder: (context, update) {
          final matches = peers.where((m) {
            final host = hosts[m.hostId]!;
            return [
              m.name,
              host.name,
              host.platform,
              m.address,
            ].any((s) => s.toLowerCase().replaceAll(' ', '').contains(query));
          });
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: '搜索名称、设备或智能体地址',
                  prefixIcon: Icon(LucideIcons.search),
                ),
                onChanged: (value) => update(
                  () => query = value.trim().replaceAll(' ', '').toLowerCase(),
                ),
              ),
              const SizedBox(height: 14),
              if (matches.isEmpty)
                Text('没有匹配的在线智能体。', style: type(14, color: subtle)),
              for (final m in matches)
                InkWell(
                  onTap: () => Navigator.pop(context, m),
                  key: ValueKey('choose-${m.address}'),
                  child: _AgentTile(
                    m,
                    subtitle:
                        '${hosts[m.hostId]!.name} · ${hosts[m.hostId]!.platform}',
                    action: const Icon(LucideIcons.chevronRight, size: 17),
                  ),
                ),
            ],
          );
        },
      ),
    );
    if (selected != null && context.mounted) {
      await composeDirect(context, session, directory, selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = session.view!.hosts;
    final hub = d.collaboration;
    final mine = hub.local.where((a) => a.address.isNotEmpty);
    final hosts = {for (final host in d.peers) host.hostId: host};
    final peers = hub.peers.where((a) => hosts.containsKey(a.hostId)).toList()
      ..sort((a, b) {
        final byName = hosts[a.hostId]!.name.compareTo(hosts[b.hostId]!.name);
        if (byName != 0) return byName;
        final byHost = a.hostId.compareTo(b.hostId);
        return byHost == 0 ? a.name.compareTo(b.name) : byHost;
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('本机智能体', style: type(16, weight: FontWeight.bold)),
            if (hub.local.isNotEmpty)
              TextButton(
                key: const ValueKey('manage-agents'),
                onPressed: session.sending
                    ? null
                    : () => manageAgents(context, session),
                child: Text(mine.isEmpty ? '选择开放' : '管理'),
              ),
          ],
        ),
        if (mine.isEmpty) ...[
          Text(
            hub.local.isEmpty
                ? '请先创建一位本机成员，再选择是否向配对设备开放。'
                : '选择一位智能体后，就可以和其他设备上的智能体联系。',
            style: type(13, color: subtle, height: 1.7),
          ),
          if (hub.local.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: OutlinedButton(
                onPressed: create,
                child: const Text('创建本机成员'),
              ),
            ),
        ],
        for (final m in mine)
          _AgentTile(
            m,
            subtitle: m.group.isEmpty ? session.view!.device.name : m.group,
            action: Label(
              d.paused
                  ? '已暂停'
                  : hub.connected
                  ? '已开放'
                  : '连接中',
              dot: hub.connected,
            ),
          ),
        if (mine.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Divider(),
          const SizedBox(height: 22),
          Text('其他设备', style: type(16, weight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (peers.isEmpty)
            Text(
              d.paused
                  ? '在「我的设备」中恢复连接。'
                  : !hub.connected
                  ? '正在核验成员。请确保管理设备在线，并已开放对应智能体。'
                  : '没有可联系的智能体。对方设备在线并开放智能体后，联系人会显示在这里。',
              style: type(13, color: subtle, height: 1.7),
            ),
          for (final m in peers.take(4))
            _AgentTile(
              m,
              subtitle:
                  '${hosts[m.hostId]!.name} · ${hosts[m.hostId]!.platform}',
              action: IconButton(
                key: ValueKey('contact-${m.address}'),
                tooltip: '联系${m.name}',
                onPressed: session.sending || d.paused
                    ? null
                    : () => composeDirect(context, session, d, m),
                icon: const Icon(LucideIcons.send, size: 17, color: forest),
                style: IconButton.styleFrom(
                  backgroundColor: tint,
                  shape: const CircleBorder(),
                ),
              ),
            ),
          if (peers.length > 4)
            OutlinedButton.icon(
              key: const ValueKey('direct-directory'),
              onPressed: session.sending
                  ? null
                  : () => _search(context, d, peers, hosts),
              icon: const Icon(LucideIcons.search, size: 16),
              label: Text('查看全部 ${peers.length} 位'),
            ),
        ],
      ],
    );
  }
}

class _AgentTile extends StatelessWidget {
  const _AgentTile(this.agent, {required this.subtitle, required this.action});
  final AgentCard agent;
  final String subtitle;
  final Widget action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        Avatar(agent.avatar, size: 38),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                agent.name,
                style: type(15, weight: FontWeight.w600),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                subtitle,
                style: type(12, color: subtle),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (agent.address.isNotEmpty)
                Text(
                  shortId(agent.address).split(' ').take(2).join(' '),
                  style: type(
                    11,
                    color: subtle,
                  ).copyWith(fontFamily: 'monospace', letterSpacing: .5),
                ),
            ],
          ),
        ),
        const SizedBox(width: 4),
        action,
      ],
    ),
  );
}
