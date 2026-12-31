import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons/lucide_icons.dart';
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
  String? copied;

  static final _fingerprintPattern = RegExp(r'^[a-fA-F0-9]{64}$');

  bool get enabled => widget.enabled && widget.directory.change.isNotEmpty;

  Future<void> _act(
    HostDirectory displayed,
    HostAction action, {
    String? target,
    String? code,
    String? address,
  }) async {
    if (!mounted || !enabled) return;
    setState(() => error = null);
    final ok = await widget.session.manageHosts(
      displayed,
      action,
      hostId: target,
      invitation: code,
      address: address,
    );
    if (mounted && !ok) {
      setState(() => error = widget.session.error);
    }
  }

  Future<void> _enter(HostDirectory d, {bool update = false}) async {
    final code = await panel<String>(
      context,
      update ? '更新管理设备地址' : '加入个人空间',
      _EnterInvitation(update: update),
    );
    if (code != null && mounted) {
      String? pin;
      if (!update && d.requiresManualPairing) {
        pin = await panel<String>(
          context,
          '核对新管理设备',
          const _FingerprintEntry(replacement: true),
        );
        if (pin == null) return;
      }
      await _act(
        d,
        update ? HostAction.UPDATE_ROUTE : HostAction.JOIN_SPACE,
        target: pin,
        code: update ? null : code,
        address: update ? code : null,
      );
    }
  }

  Future<void> _copy(HostDirectory d) async {
    try {
      await Clipboard.setData(ClipboardData(text: d.invitation));
      if (mounted) {
        setState(() {
          copied = d.change;
          error = null;
        });
      }
    } on PlatformException {
      if (mounted) setState(() => error = '复制失败，请检查剪贴板权限。');
    }
  }

  Future<void> _revoke(HostDirectory d, LinkedHost peer) async {
    final remove = await confirm(
      context,
      '移除「${peer.name}」？',
      '设备指纹  ${_printId(peer.hostId)}\n移除后，这台设备无法继续同步目录或发起协作。重新加入需要再次邀请并确认。已保存到对方的目录无法远程删除。',
      '确认移除',
    );
    if (remove) await _act(d, HostAction.REVOKE_HOST, target: peer.hostId);
  }

  Future<void> _retire(HostDirectory d) async {
    final wasMember = d.role == HostRole.PARTICIPANT;
    final lost = wasMember
        ? d.managerId
        : await panel<String>(context, '管理设备遗失', const _FingerprintEntry());
    if (!mounted || lost == null) return;
    final agreed = await panel<bool>(
      context,
      '在本机停用旧管理设备？',
      Builder(
        builder: (dialog) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Identity('旧管理设备', lost, full: true),
            if (_isDesignatedParticipant(d))
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  '这将放弃本机的接任资格，无法再用本机恢复原空间编号。要保留原编号，请返回并在暂停连接后选择「接任空间管理」。',
                  style: type(14, color: danger, height: 1.5),
                ),
              ),
            const SizedBox(height: 12),
            Text(
              '本机将停用旧证书，并清除本机配对目录、配对任务及未发送内容。其他设备须分别确认。'
              '之后须重新邀请并核对指纹。遗失设备已保存的内容无法远程擦除。',
              style: type(14, color: body, height: 1.6),
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: danger),
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('停用旧配对'),
            ),
          ],
        ),
      ),
    );
    if (agreed == true) {
      await _act(d, HostAction.RETIRE_LOST_MANAGER, target: lost);
    }
  }

  bool _isDesignatedParticipant(HostDirectory d) =>
      d.supportsManagerRecovery &&
      d.role == HostRole.PARTICIPANT &&
      d.hostId.isNotEmpty &&
      d.recoveryManagerId == d.hostId;

  bool _canManageRecovery(HostDirectory d, bool live) =>
      live &&
      enabled &&
      d.supportsManagerRecovery &&
      d.role == HostRole.MANAGER &&
      !d.paused &&
      d.invitation.isEmpty &&
      d.secondsLeft == 0 &&
      !d.hasPending();

  List<LinkedHost> _recoveryCandidates(HostDirectory d) =>
      d.peers
          .where((peer) => _fingerprintPattern.hasMatch(peer.hostId))
          .toList()
        ..sort((a, b) => (b.online ? 1 : 0).compareTo(a.online ? 1 : 0));

  LinkedHost? _peerById(HostDirectory d, String hostId) {
    for (final peer in d.peers) {
      if (peer.hostId == hostId) return peer;
    }
    return null;
  }

  Future<void> _setRecoveryManager(HostDirectory d) async {
    final candidates = _recoveryCandidates(d);
    if (!_canManageRecovery(d, widget.session.online) ||
        d.recoveryManagerId.isNotEmpty ||
        candidates.isEmpty) {
      return;
    }
    final selected = await panel<String>(
      context,
      '指定接任管理设备',
      _RecoveryManagerPicker(
        candidates: candidates,
        selectedId: d.recoveryManagerId,
      ),
    );
    if (!mounted || selected == null) return;
    final peer = candidates.firstWhere((item) => item.hostId == selected);
    final agreed = await confirm(
      context,
      '核对接任设备',
      '设备名称  ${peer.name}\n设备指纹  ${_printId(peer.hostId, full: true)}\n'
          '只指定这一台已配对设备。接任设备要在认证目录中看到自己的指纹后才可恢复。'
          '在线状态不代表指定已经送达。离线设备可能仍显示旧指定。',
      '确认指定',
    );
    if (agreed) {
      await _act(d, HostAction.SET_RECOVERY_MANAGER, target: peer.hostId);
    }
  }

  Future<void> _clearRecoveryManager(HostDirectory d) async {
    if (!_canManageRecovery(d, widget.session.online) ||
        d.recoveryManagerId.isEmpty) {
      return;
    }
    final designated = _peerById(d, d.recoveryManagerId);
    final name = designated?.name ?? '当前指定的设备';
    final clear = await confirm(
      context,
      '撤销接任指定？',
      '设备名称  $name\n'
          '设备指纹  ${_printId(d.recoveryManagerId, full: true)}\n'
          '撤销会在各设备收到最新认证目录后生效。未同步的离线设备可能仍保留旧指定。',
      '撤销指定',
    );
    if (clear) {
      await _act(
        d,
        HostAction.CLEAR_RECOVERY_MANAGER,
        target: d.recoveryManagerId,
      );
    }
  }

  Future<void> _recoverManagement(HostDirectory d) async {
    if (!widget.session.online ||
        !enabled ||
        !d.supportsManagerRecovery ||
        !d.paused ||
        !_isDesignatedParticipant(d) ||
        d.managerId.isEmpty) {
      return;
    }
    final recover = await panel<bool>(
      context,
      '确认接任空间管理？',
      Builder(
        builder: (dialog) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Identity('原管理设备', d.managerId, full: true),
            _Identity('已指定的本机', d.hostId, full: true),
            const SizedBox(height: 12),
            Text(
              '恢复会保留原空间编号，并停用旧管理员证书。系统会清除旧设备链接和在途授权。'
              '不会自动继承历史记录或成员。本机将继续保持暂停。完成后请手动恢复连接，再逐台邀请成员。'
              '离线设备不会被此操作直接影响。请确认本机已显示为当前指定接任者。',
              style: type(14, color: body, height: 1.6),
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: danger),
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('确认接任并停用旧管理员'),
            ),
          ],
        ),
      ),
    );
    if (recover == true) {
      await _act(d, HostAction.RECOVER_MANAGEMENT, target: d.managerId);
    }
  }

  Widget? _recoveryControls(HostDirectory d, bool live) {
    if (!d.supportsManagerRecovery) return null;
    if (d.role == HostRole.MANAGER) {
      final canManage = _canManageRecovery(d, live);
      final candidates = _recoveryCandidates(d);
      final current = _peerById(d, d.recoveryManagerId);
      return ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.zero,
        title: const Text('接任管理设置'),
        subtitle: Text(
          d.recoveryManagerId.isEmpty
              ? '尚未指定接任者'
              : current == null
              ? '指定设备暂未同步到成员目录'
              : '已指定 · ${current.name} · ${current.online ? '在线' : '离线'}',
          style: type(12, color: subtle),
        ),
        children: [
          if (d.recoveryManagerId.isNotEmpty)
            _Identity('当前接任设备', d.recoveryManagerId, full: true),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              d.recoveryManagerId.isEmpty
                  ? '在线设备优先列出。在线状态不代表指定已送达。接任设备需先确认目录已将本机指定。'
                  : '撤销会在各设备收到最新认证目录后生效。未同步的离线设备可能仍保留旧指定。',
              style: type(12, color: subtle, height: 1.5),
            ),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              if (d.recoveryManagerId.isEmpty)
                TextButton(
                  onPressed: canManage && candidates.isNotEmpty
                      ? () => _setRecoveryManager(d)
                      : null,
                  child: const Text('指定接任者'),
                ),
              if (d.recoveryManagerId.isNotEmpty)
                TextButton(
                  onPressed: canManage ? () => _clearRecoveryManager(d) : null,
                  child: const Text('撤销接任指定'),
                ),
            ],
          ),
        ],
      );
    }
    if (d.role != HostRole.PARTICIPANT || d.recoveryManagerId.isEmpty) {
      return null;
    }
    final nominated = _isDesignatedParticipant(d);
    final peer = _peerById(d, d.recoveryManagerId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExpansionTile(
          key: ValueKey((d.managerId, d.recoveryManagerId)),
          dense: true,
          tilePadding: EdgeInsets.zero,
          title: Text(
            nominated ? '本机已被指定为接任设备' : '接任设备 · ${peer?.name ?? '查看指纹'}',
            style: type(13, color: body),
          ),
          children: [
            _Identity('已同步的接任设备', d.recoveryManagerId, full: true),
            Text(
              nominated
                  ? '以本机最近同步的名册为准。确认管理设备遗失后，先暂停连接，再接任。'
                  : '以本机最近同步的名册为准。重新加入原空间前，请核对接任设备的完整指纹。',
              style: type(12, color: subtle, height: 1.5),
            ),
            if (nominated && d.supportsManagerRetirement && live && enabled)
              TextButton(
                onPressed: () => _retire(d),
                child: const Text('放弃接任并停用旧配对'),
              ),
          ],
        ),
        if (nominated && d.paused && live && enabled)
          TextButton.icon(
            onPressed: () => _recoverManagement(d),
            icon: Icon(LucideIcons.shieldCheck, size: 16),
            label: const Text('接任空间管理'),
          ),
      ],
    );
  }

  Future<void> _leave(HostDirectory d) async {
    final manager = d.role == HostRole.MANAGER;
    final leave = await confirm(
      context,
      manager ? '关闭个人空间？' : '退出个人空间？',
      manager
          ? '关闭后将清除本机的空目录和配对设备的任务记录。再次邀请会创建新空间。'
          : '${_isDesignatedParticipant(d) ? '退出会清除本机接任资格。' : ''}'
                '本机会断开连接，清除已保存的设备目录和配对设备的任务记录。请在管理设备上同步移除本机，以撤销访问权。',
      manager ? '确认关闭' : '确认退出',
    );
    if (leave) await _act(d, HostAction.LEAVE_SPACE);
  }

  Widget _pairing(HostDirectory d) {
    final joining = d.role == HostRole.JOINING;
    final candidate = joining ? d.hostId : d.pending.hostId;
    final canCopy = d.invitation.isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                joining
                    ? '等待管理设备确认'
                    : d.hasPending()
                    ? '核对申请设备'
                    : canCopy
                    ? '一次性邀请'
                    : '正在验证设备身份',
                style: type(15, weight: FontWeight.w700),
              ),
              Label('剩余 ${d.secondsLeft} 秒', bg: Colors.white),
            ],
          ),
          const SizedBox(height: 8),
          if (d.hasPending())
            Text(
              '${d.pending.name} · ${d.pending.platform}',
              style: type(15, weight: FontWeight.w600),
            ),
          Text(
            canCopy
                ? '将邀请私下发给同一局域网中的设备，在对方的「我的设备」里选择「加入空间」。每次邀请限一台。'
                : joining || d.hasPending()
                ? '请在两台设备上核对以下两组指纹。全部一致后，在管理设备上确认。'
                : '等待对方证明身份。如果设备不符或长时间未响应，请取消并重新邀请。',
            style: type(13, color: body, height: 1.6),
          ),
          _Identity('管理设备', d.managerId, full: d.requiresManualPairing),
          if (canCopy && d.retiredManagerId.isNotEmpty)
            _Identity('已停用的旧管理设备', d.retiredManagerId, full: true),
          if (candidate.isNotEmpty)
            _Identity('申请设备', candidate, full: d.requiresManualPairing),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (canCopy)
                FilledButton.icon(
                  onPressed: enabled ? () => _copy(d) : null,
                  icon: Icon(
                    copied == d.change ? LucideIcons.check : LucideIcons.copy,
                    size: 16,
                  ),
                  label: Text(copied == d.change ? '已复制邀请' : '复制邀请'),
                ),
              if (d.hasPending())
                FilledButton(
                  onPressed: enabled
                      ? () => _act(
                          d,
                          HostAction.CONFIRM_HOST,
                          target: d.pending.hostId,
                        )
                      : null,
                  child: const Text('指纹一致，允许加入'),
                ),
              TextButton(
                onPressed: enabled
                    ? () => _act(d, HostAction.CANCEL_PAIRING)
                    : null,
                child: Text(joining ? '取消申请' : '取消邀请'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.directory;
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
        : d.role == HostRole.JOINING
        ? '正在加入'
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
            Text('个人空间', style: type(16, weight: FontWeight.w700)),
            Label(
              status,
              fg: active ? forest : subtle,
              bg: active ? tint : surface,
              dot: active,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          !live
              ? '本机服务未连接，设备状态暂不可用。'
              : d.change.isEmpty
              ? '设备关联暂不可用，本机工作区仍可使用。'
              : d.paused
              ? '本机已停止同步。恢复连接后将重新验证设备身份。'
              : manager
              ? '本机管理手动配对的设备。只有你指定的智能体会接受配对设备的请求。'
              : member
              ? '管理设备同步成员状态。手动配对不会共享本机文件。'
              : '同账号设备可以直接聊天，无需配对。手动配对默认只同步设备信息和模型就绪状态。',
          style: type(13, color: subtle, height: 1.6),
        ),
        if (d.requiresManualPairing && !pairing && !member && !manager)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '旧管理证书已在本机停用。用本机管理新空间，选择「邀请设备」。使用另一台管理设备，选择「加入空间」并核对新指纹。',
              style: type(13, color: body, height: 1.6),
            ),
          ),
        if (d.change.isNotEmpty && (manager || member) && !pairing)
          _Identity('本机', d.hostId, full: d.requiresManualPairing),
        if (member && d.requiresManualPairing && !pairing)
          _Identity('管理设备', d.managerId, full: true),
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
        if (pairing) _pairing(d),
        ?_recoveryControls(d, live),
        if (d.supportsManagerRetirement &&
            live &&
            d.change.isNotEmpty &&
            (!manager || d.peers.isEmpty) &&
            !_isDesignatedParticipant(d))
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: enabled ? () => _retire(d) : null,
              child: const Text('管理设备遗失'),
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
              if (!member && !d.paused)
                FilledButton.icon(
                  onPressed: enabled
                      ? () => _act(d, HostAction.CREATE_INVITE)
                      : null,
                  icon: Icon(LucideIcons.plus, size: 16),
                  label: const Text('邀请设备'),
                ),
              if (!manager && !d.paused)
                TextButton(
                  onPressed: enabled && !checking
                      ? () => _enter(d, update: member)
                      : null,
                  child: Text(member ? '更新地址' : '加入空间'),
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
              if (member || manager && d.peers.isEmpty)
                TextButton(
                  onPressed: enabled ? () => _leave(d) : null,
                  child: Text(manager ? '关闭空间' : '退出空间'),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _Identity extends StatelessWidget {
  const _Identity(this.label, this.id, {this.full = false});
  final bool full;
  final String label;
  final String id;
  @override
  Widget build(BuildContext context) {
    final value = _printId(id, full: full);
    final style = type(
      12,
      color: forest,
      weight: FontWeight.w600,
    ).copyWith(fontFamily: 'monospace', letterSpacing: 0.5);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 10,
        runSpacing: 2,
        children: [
          Text('$label指纹', style: type(12, color: subtle)),
          if (full)
            SelectableText(value, style: style)
          else
            Text(value, style: style),
        ],
      ),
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
              tooltip: '移除设备',
              icon: Icon(LucideIcons.unlink, size: 17, color: subtle),
            ),
        ],
      ),
    );
  }
}

class _EnterInvitation extends StatefulWidget {
  const _EnterInvitation({required this.update});
  final bool update;

  @override
  State<_EnterInvitation> createState() => _EnterInvitationState();
}

class _EnterInvitationState extends State<_EnterInvitation> {
  final code = TextEditingController();
  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        widget.update
            ? '输入管理设备「我的设备」中显示的局域网地址。身份验证通过才会更新，无需重新邀请。'
            : '仅粘贴自己管理设备发来的邀请。申请时会发送本机公钥证书、名称、系统和模型就绪状态。',
        style: type(14, color: body, height: 1.6),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: code,
        autofocus: true,
        maxLength: widget.update ? 15 : 2048,
        autocorrect: false,
        enableSuggestions: false,
        obscureText: !widget.update,
        decoration: InputDecoration(
          labelText: widget.update ? '管理设备 IPv4 地址' : '粘贴一次性邀请',
          counterText: '',
        ),
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: code.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, code.text.trim()),
        child: Text(widget.update ? '确认更新' : '申请加入'),
      ),
    ],
  );
}

class _FingerprintEntry extends StatefulWidget {
  const _FingerprintEntry({this.replacement = false});
  final bool replacement;

  @override
  State<_FingerprintEntry> createState() => _FingerprintEntryState();
}

class _FingerprintEntryState extends State<_FingerprintEntry> {
  String fingerprint = '';

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        widget.replacement
            ? '在新管理设备的邀请窗口查看完整指纹，通过独立渠道核对后粘贴。'
            : '从仍与旧管理设备配对的电脑打开「管理设备遗失」，取得旧管理设备的完整指纹。',
        style: type(14, color: body, height: 1.6),
      ),
      const SizedBox(height: 12),
      TextField(
        autofocus: true,
        autocorrect: false,
        enableSuggestions: false,
        maxLength: 96,
        decoration: InputDecoration(
          labelText: widget.replacement ? '新管理设备完整指纹' : '旧管理设备完整指纹',
        ),
        onChanged: (value) => setState(
          () =>
              fingerprint = value.replaceAll(RegExp(r'\s+'), '').toLowerCase(),
        ),
      ),
      FilledButton(
        onPressed: RegExp(r'^[a-f0-9]{64}$').hasMatch(fingerprint)
            ? () => Navigator.pop(context, fingerprint)
            : null,
        child: Text(widget.replacement ? '指纹已核对，申请加入' : '核对旧配对'),
      ),
    ],
  );
}

class _RecoveryManagerPicker extends StatefulWidget {
  const _RecoveryManagerPicker({
    required this.candidates,
    required this.selectedId,
  });

  final List<LinkedHost> candidates;
  final String selectedId;

  @override
  State<_RecoveryManagerPicker> createState() => _RecoveryManagerPickerState();
}

class _RecoveryManagerPickerState extends State<_RecoveryManagerPicker> {
  late String? selectedId;

  @override
  void initState() {
    super.initState();
    selectedId =
        widget.candidates.any((peer) => peer.hostId == widget.selectedId)
        ? widget.selectedId
        : null;
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        '只能选择已配对成员。在线设备优先列出，离线设备也可指定。'
        '接任设备必须先看到认证目录已将本机指定为接任者。',
        style: type(14, color: body, height: 1.6),
      ),
      const SizedBox(height: 8),
      RadioGroup<String>(
        groupValue: selectedId,
        onChanged: (value) => setState(() => selectedId = value),
        child: Column(
          children: [
            for (final peer in widget.candidates)
              MergeSemantics(
                child: InkWell(
                  key: ValueKey('recovery-${peer.hostId}'),
                  onTap: () => setState(() => selectedId = peer.hostId),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Radio<String>(value: peer.hostId),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                peer.name,
                                style: type(14, weight: FontWeight.w600),
                              ),
                              Text(
                                '${peer.platform} · ${peer.online ? '在线' : '离线'}',
                                style: type(12, color: subtle),
                              ),
                              _Identity('设备', peer.hostId, full: true),
                            ],
                          ),
                        ),
                        TextButton(
                          key: ValueKey('select-recovery-${peer.hostId}'),
                          onPressed: () =>
                              setState(() => selectedId = peer.hostId),
                          child: Text(selectedId == peer.hostId ? '已选中' : '选择'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: selectedId == null
            ? null
            : () => Navigator.pop(context, selectedId),
        child: const Text('核对并指定'),
      ),
    ],
  );
}
