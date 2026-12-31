import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'controller.dart';

/// A device with no local chat history can still reach a whole workspace.
/// Offer a choice without opening any private thread or marking it read.
class WorkspaceWelcome extends StatelessWidget {
  const WorkspaceWelcome({
    super.key,
    required this.state,
    required this.select,
    required this.add,
    required this.group,
    required this.devices,
  });

  final WorkspaceController state;
  final ValueChanged<String> select;
  final VoidCallback add, group, devices;

  Iterable<AccountAgent> _suggestions(List<AccountDevice> hosts) sync* {
    // Offer one contact per Host before filling the rest of the list.
    for (final online in [true, false]) {
      final from = hosts.where((d) => d.online == online);
      for (final device in from) {
        yield device.agents.first;
      }
      for (final device in from) {
        yield* device.agents.skip(1);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final hosts = state.accountDevices
        .where((d) => d.agents.isNotEmpty)
        .toList();
    final available = hosts.isNotEmpty;
    final controller = state.controlsOtherHosts;
    final count = hosts.fold(0, (n, d) => n + d.agents.length);
    final connected = state.directoryReady
        ? hosts.where((d) => d.online).length
        : 0;
    final title = available
        ? '选择智能体开始对话'
        : controller
        ? '连接你的智能体'
        : '添加你的第一个智能体';
    final hint = state.directoryPaused
        ? '设备目录正在重连。已保存的对话和草稿仍可查看。'
        : available
        ? '$count 位智能体 · $connected / ${hosts.length} 台设备在线'
        : controller
        ? state.directoryReady
              ? '在电脑上用同一 GitHub 账号登录 OnAgents，添加智能体后，它们会自动出现在这里。'
              : '正在同步账号下的设备。请确认本机和运行智能体的电脑已联网。'
        : '为它取个名字，写下职责，就可以开始一对一对话。';
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ClipRRect(
                borderRadius: BorderRadius.all(Radius.circular(20)),
                child: RouteArt(),
              ),
              SizedBox(height: available ? 20 : 27),
              Text(
                title,
                style: type(23, weight: FontWeight.w700),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                hint,
                style: type(14, color: subtle, height: 1.6),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: available ? 14 : 23),
              if (available) ...[
                for (final agent in _suggestions(hosts).take(4))
                  _contact(agent),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: state.ready && state.directoryReady ? group : null,
                  icon: const Icon(LucideIcons.users, size: 17),
                  label: const Text('发起群聊'),
                ),
                if (count > 4)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      '在侧栏的 Agents 中查看全部智能体',
                      style: type(13, color: subtle),
                    ),
                  ),
              ] else ...[
                if (!controller)
                  FilledButton.icon(
                    onPressed: state.ready ? add : null,
                    icon: const Icon(LucideIcons.plus, size: 17),
                    label: const Text('添加智能体'),
                  ),
                if (state.session.view?.hasDevice() == true)
                  TextButton(
                    onPressed: state.ready ? devices : null,
                    child: Text(controller ? '查看本机设备' : '关联其他设备'),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _contact(AccountAgent agent) {
    final id = 'remote/${agent.id}';
    final online = state.memberOnline(id);
    return ListTile(
      key: ValueKey('welcome-$id'),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      minVerticalPadding: 5,
      leading: Avatar(agent.avatar, size: 37),
      title: Text(
        agent.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: type(16, weight: FontWeight.w600),
      ),
      subtitle: Text(
        state.memberDeviceLabel(id),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: type(13, color: subtle),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Dot(online ? teal : muted, size: 7),
          const SizedBox(width: 5),
          Text(
            state.memberStatus(id, showHostBusy: false),
            style: type(12, color: online ? teal : muted),
          ),
          const SizedBox(width: 5),
          const Icon(LucideIcons.chevronRight, size: 15),
        ],
      ),
      onTap: state.ready ? () => select(id) : null,
    );
  }
}
