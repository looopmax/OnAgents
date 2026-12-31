import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

/// Only show the diagnosis supplied by the local Harness. The absence of
/// direct heartbeats alone cannot identify a firewall or an offline peer.
class ConnectionHelp extends StatelessWidget {
  const ConnectionHelp(this.issue, {super.key});

  final HostLinkIssue issue;

  @override
  Widget build(BuildContext context) {
    final (icon, heading, detail) = switch (issue) {
      HostLinkIssue.LINK_OFFLINE => (
        LucideIcons.cloudOff,
        '管理设备已离线',
        '请确认对方的本机服务正在运行。设备上线后会自动重连。',
      ),
      HostLinkIssue.LINK_SLEEPING => (
        LucideIcons.moon,
        '管理设备正在休眠',
        '请唤醒管理设备。恢复网络后会自动重连。',
      ),
      HostLinkIssue.LINK_UDP_DENIED => (
        LucideIcons.shieldAlert,
        '本机不允许 UDP 连接',
        '请检查 OnAgents 的网络权限，或请网络管理员确认是否允许局域网 UDP 47719。',
      ),
      HostLinkIssue.LINK_PUNCH_TIMEOUT => (
        LucideIcons.network,
        '跨网络直连超时',
        '严格的 NAT 或防火墙可能限制了 UDP。请让两台设备接入同一个可信局域网，再重试连接。',
      ),
      HostLinkIssue.LINK_IDENTITY => (
        LucideIcons.keyRound,
        '设备身份未通过验证',
        '已保留原地址。请核对管理设备的证书指纹和当前地址。指纹不同请勿继续。',
      ),
      HostLinkIssue.LINK_TIMEOUT => (
        LucideIcons.clock,
        '管理设备未响应',
        '请确认双方在同一个可信局域网。地址变更后会先验证设备身份，也可以手动更新地址。',
      ),
      HostLinkIssue.LINK_NO_ROUTE => (
        LucideIcons.wifiOff,
        '本机没有可用的局域网地址',
        '请连接管理设备所在的可信网络，再重试连接。',
      ),
      _ => (null, '', ''),
    };
    if (icon == null) return const SizedBox.shrink();
    final color = issue == HostLinkIssue.LINK_IDENTITY ? danger : amber;
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Icon(icon, size: 16, color: color),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  heading,
                  style: type(13, color: color, weight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Text(detail, style: type(13, color: subtle, height: 1.6)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
