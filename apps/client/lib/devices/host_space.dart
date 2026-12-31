import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'connection_help.dart';

/// This is the local Host's view of a space. Nearby announcements never
/// enter this list or become targets of a membership operation.
class HostSpace extends StatefulWidget {
  const HostSpace({
    super.key,
    required this.session,
    required this.directory,
    required this.enabled,
  });

  final LocalSession session;
  final HostDirectory directory;
  final bool enabled;

  @override
  State<HostSpace> createState() => _HostSpaceState();
}

String _printId(String id, {bool full = false}) => RegExp(r'.{1,4}')
    .allMatches(id.toUpperCase())
    .take(full ? 16 : 4)
    .map((part) => part.group(0))
    .join(' ');

class _HostSpaceState extends State<HostSpace> {
  String? error;

  bool get enabled => widget.enabled && widget.directory.change.isNotEmpty;

  Future<void> _act(
    HostDirectory displayed,
    HostAction action, {
    String? target,
    String? address,
  }) async {
    if (!mounted || !enabled) return;
    setState(() => error = null);
    final ok = await widget.session.manageHosts(
      displayed,
      action,
      hostId: target,
      address: address,
    );
    if (mounted && !ok) {
      setState(() => error = widget.session.error);
    }
  }

  Future<void> _updateAddress(HostDirectory d) async {
    final address = await panel<String>(
      context,
      '更新管理设备地址',
      const _AddressEntry(),
    );
    if (address != null) {
      await _act(d, HostAction.UPDATE_ROUTE, address: address);
    }
  }

  Future<void> _revoke(HostDirectory d, LinkedHost peer) async {
    final remove = await confirm(
      context,
      '删除「${peer.name}」？',
      '设备指纹  ${_printId(peer.hostId, full: true)}\n删除后，这台设备无法继续同步目录或发起协作。已保存到对方的目录无法远程删除。',
      '确认删除',
    );
    if (remove) await _act(d, HostAction.REVOKE_HOST, target: peer.hostId);
  }

  Future<void> _leave(HostDirectory d) async {
    if (await confirm(
      context,
      '解除本机关联？',
      '本机会断开连接，清除已保存的设备目录和关联设备的任务记录。请同时在管理设备上删除本机，以取消访问权限。',
      '确认解除',
    )) {
      await _act(d, HostAction.LEAVE_SPACE);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.directory;

    if (d.peers.isEmpty && d.change.isNotEmpty) return const SizedBox.shrink();
    final live = widget.session.online;
    final manager = d.role == HostRole.MANAGER;
    final member = d.role == HostRole.PARTICIPANT;
    final pairing = d.secondsLeft > 0 && live;
    final checking = d.checkingAddress.isNotEmpty;
    final waiting =
        member && !d.peers.any((p) => p.hostId == d.managerId && p.online);
    final canReconnect =
        live && waiting && !checking && !d.paused && d.change.isNotEmpty;
    final connected = d.peers.where((p) => p.online).length + 1;
    final count = d.peers.length + 1;
    final active =
        live &&
        d.change.isNotEmpty &&
        !checking &&
        !waiting &&
        !d.paused &&
        (manager || member);
    final status = !live || d.change.isEmpty
        ? '暂不可用'
        : d.paused
        ? '连接已暂停'
        : checking
        ? '正在核验地址'
        : waiting
        ? '管理设备未连接'
        : manager || member
        ? '$connected / $count 台在线'
        : '仅本机';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text('已关联设备', style: type(16, weight: FontWeight.w700)),
            Label(
              status,
              fg: active ? forest : subtle,
              bg: active ? tint : surface,
              dot: active,
            ),
          ],
        ),

        if (d.change.isEmpty)
          Text('设备关联暂不可用，本机工作区仍可使用。', style: type(13, color: subtle)),
        if (live && d.managerAddress.isNotEmpty && !pairing && !d.paused)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(
              checking
                  ? '正在验证 ${d.checkingAddress} 的身份…'
                  : '管理设备地址  ${d.managerAddress}',
              style: type(12, color: subtle),
            ),
          ),
        if (canReconnect &&
            error == null &&
            d.linkIssue != HostLinkIssue.NO_LINK_ISSUE)
          ConnectionHelp(d.linkIssue)
        else if (d.notice.isNotEmpty || error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              error ?? d.notice,
              style: type(13, color: error == null ? amber : danger),
            ),
          ),
        for (final peer in d.peers)
          _LinkedTile(
            key: ValueKey(peer.hostId),
            peer: peer,
            manager: peer.hostId == d.managerId,
            live: live && !d.paused && (!waiting || peer.hostId == d.managerId),
            removable: manager,
            remove: enabled && !pairing ? () => _revoke(d, peer) : null,
          ),
        if (!pairing && d.change.isNotEmpty && d.role != HostRole.JOINING) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 5,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (canReconnect && d.supportsLinkRetry)
                TextButton.icon(
                  onPressed: enabled
                      ? () => _act(d, HostAction.RETRY_LINK)
                      : null,
                  icon: Icon(LucideIcons.rotateCw, size: 15),
                  label: const Text('重试连接'),
                ),

              if (member && !d.paused)
                TextButton(
                  onPressed: enabled && !checking
                      ? () => _updateAddress(d)
                      : null,
                  child: const Text('更新地址'),
                ),
              if (manager || member)
                TextButton(
                  onPressed: enabled
                      ? () => _act(
                          d,
                          d.paused
                              ? HostAction.RESUME_LINKS
                              : HostAction.PAUSE_LINKS,
                        )
                      : null,
                  child: Text(d.paused ? '恢复连接' : '暂停连接'),
                ),

              if (member)
                TextButton(
                  onPressed: enabled ? () => _leave(d) : null,
                  child: const Text('解除关联'),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _LinkedTile extends StatelessWidget {
  const _LinkedTile({
    super.key,
    required this.peer,
    required this.manager,
    required this.live,
    required this.removable,
    required this.remove,
  });

  final LinkedHost peer;
  final bool manager, live, removable;
  final VoidCallback? remove;

  @override
  Widget build(BuildContext context) {
    final online = live && peer.online;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(14),
      ),
      padding: const EdgeInsets.fromLTRB(10, 12, 6, 12),
      child: Row(
        children: [
          DeviceArt(shapeFor(peer.platform), size: 42),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  peer.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: type(15, weight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Dot(online ? teal : muted, size: 6),
                    Text(
                      !live
                          ? '未同步'
                          : online
                          ? '在线'
                          : '离线',
                      style: type(12, color: online ? forest : subtle),
                    ),
                    if (manager) Text('管理设备', style: type(12, color: forest)),
                    Text(peer.platform, style: type(12, color: subtle)),
                    if (online && peer.modelReady)
                      Text('模型就绪', style: type(12, color: forest)),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  _printId(peer.hostId),
                  style: type(
                    11,
                    color: subtle,
                  ).copyWith(fontFamily: 'monospace'),
                ),
              ],
            ),
          ),
          if (removable)
            IconButton(
              onPressed: remove,
              tooltip: '删除设备',
              icon: Icon(LucideIcons.trash2, size: 17, color: subtle),
            ),
        ],
      ),
    );
  }
}

class _AddressEntry extends StatefulWidget {
  const _AddressEntry();

  @override
  State<_AddressEntry> createState() => _AddressEntryState();
}

class _AddressEntryState extends State<_AddressEntry> {
  final address = TextEditingController();
  @override
  void dispose() {
    address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('输入管理设备的局域网地址，身份验证通过后才会更新。'),
      const SizedBox(height: 16),
      TextField(
        controller: address,
        autofocus: true,
        maxLength: 15,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(labelText: '管理设备 IPv4 地址', counterText: ''),
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: address.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, address.text.trim()),
        child: Text('确认更新'),
      ),
    ],
  );
}
