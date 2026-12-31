import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart' show DeviceFacts;
import 'package:onagents_ui/onagents_ui.dart';

import '../workspace/controller.dart';
import '../workspace/devices.dart';
import 'acp_details.dart';
import 'harness_manager.dart';

/// An account route is independent of direct pairing. Opening the sheet only
/// checks the local Harness. Asking the peer is always a separate action.
Future<void> showHostStatus(
  BuildContext context,
  WorkspaceController state,
  AccountDevice device,
) async {
  await panel<void>(
    context,
    '设备运行状态',
    _HostInspection(state: state, peer: device.deepCopy()),
    width: 510,
  );
}

class _HostInspection extends StatefulWidget {
  const _HostInspection({required this.state, required this.peer});
  final WorkspaceController state;
  final AccountDevice peer;

  @override
  State<_HostInspection> createState() => _HostInspectionState();
}

class _HostInspectionState extends State<_HostInspection> {
  late final client = HostInspector(
    widget.state.session.transport,
    widget.state.account.id,
  );
  AccountDevice get peer => widget.peer;
  AccountDevice? get current => widget.state.accountDevices
      .where((d) => d.id == peer.id && d.hostId == peer.hostId)
      .firstOrNull;
  bool get connected =>
      widget.state.directoryReady && current?.reachable() == true;
  bool get canShare => widget.state.session.supportsInference;
  String get label => current?.name ?? peer.name;
  String get identity =>
      peer.hostId.length < 8 ? peer.hostId : peer.hostId.substring(0, 8);

  InspectionState status = InspectionState.INSPECTION_NONE;
  HostReport? report;
  String? error;
  DateTime? until;
  Timer? poll, expiry, grant;
  bool busy = false;
  bool deleting = false;
  String? deleteError;
  DeviceFacts? facts;
  bool get supportsInspection =>
      widget.state.session.view?.capabilities.hostInspection == true;
  Future<void> loadFacts() async {
    final state = widget.state;
    try {
      final result = await state.directory?.inspect(
        state.account.id,
        peer.id,
        peer.hostId,
      );
      if (mounted && current != null) setState(() => facts = result);
    } catch (_) {
      // Retain the cached platform, route and heartbeat while disconnected.
    }
  }

  Future<void> remove() async {
    final state = widget.state;
    final paired = state.devices.any(
      (d) => d.id == peer.hostId && d.peer != null,
    );
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('删除设备？'),
        content: Text(
          '将「$label」从同账号设备中删除，并停用这台设备的注册。不会擦除设备上的文件或历史记录。${paired ? "已有直连配对需单独解除。" : ""}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text('确认删除', style: type(14, color: danger)),
          ),
        ],
      ),
    );
    if (!mounted || confirm != true) return;
    setState(() {
      deleting = true;
      deleteError = null;
    });
    try {
      final ok = await state.removeDevice(peer);
      if (!mounted) return;
      if (ok) {
        Navigator.pop(context);
        return;
      }
    } catch (_) {
      // Neither network failure nor a missing migration implies a deletion.
    }
    if (mounted) {
      setState(() {
        deleting = false;
        deleteError = '删除未确认，请检查连接和设备注册状态后重试。';
      });
    }
  }

  late bool online;
  bool get waiting => status == InspectionState.INSPECTION_PENDING;

  @override
  void initState() {
    super.initState();
    online = connected;
    widget.state.addListener(directoryChanged);
    unawaited(loadFacts());
    if (supportsInspection) {
      unawaited(perform(InspectionAction.CHECK_HOST_STATUS));
    }
  }

  void directoryChanged() {
    final next = connected;
    if (!mounted || next == online) return;
    setState(() {
      online = next;
      if (!next) {
        report = null;
        if (!waiting) status = InspectionState.INSPECTION_NONE;
      }
    });
  }

  @override
  void dispose() {
    widget.state.removeListener(directoryChanged);
    poll?.cancel();
    expiry?.cancel();
    grant?.cancel();
    super.dispose();
  }

  Future<void> perform(InspectionAction action) async {
    if (busy) return;
    final check = action == InspectionAction.CHECK_HOST_STATUS;
    final revoke = action == InspectionAction.STOP_SHARING_HOST_STATUS;
    if (!connected && !check && !revoke) return;
    poll?.cancel();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await client.perform(peer, action);
      if (!mounted) return;
      expiry?.cancel();
      grant?.cancel();
      setState(() {
        status = result.state;
        report = connected && result.hasReport() ? result.report : null;
        until = null;
        if (result.shareSeconds > 0) {
          final ttl = Duration(seconds: result.shareSeconds);
          until = DateTime.now().add(ttl);
          grant = Timer(ttl, () => setState(() => until = null));
        }
      });
      if (waiting) {
        poll = Timer(
          const Duration(milliseconds: 600),
          () => unawaited(perform(InspectionAction.CHECK_HOST_STATUS)),
        );
      } else if (report != null) {
        expiry = Timer(Duration(seconds: result.freshSeconds), () {
          setState(() {
            status = InspectionState.INSPECTION_EXPIRED;
            report = null;
          });
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = e is InspectionFailure ? e.message : '本机服务未确认，请检查连接后重试。';
        status = InspectionState.INSPECTION_NONE;
        report = null;
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> share() async {
    final ok = await panel<bool>(
      context,
      '共享本机状态？',
      Builder(
        builder: (dialog) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '仅允许「$label」查看本机推理能力、默认模型名称和当前工作类型。设备指纹以 $identity 开头。',
              style: type(14, color: body, height: 1.6),
            ),
            const SizedBox(height: 12),
            Text(
              '5 分钟后自动关闭，也可提前停止。不会共享任务正文、接口地址或密钥。',
              style: type(13, color: subtle, height: 1.6),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('允许查看 5 分钟'),
            ),
          ],
        ),
      ),
    );
    if (mounted && ok == true && connected) {
      await perform(InspectionAction.SHARE_HOST_STATUS);
    }
  }

  String clock(DateTime value) => [
    value.hour,
    value.minute,
    value.second,
  ].map((n) => n.toString().padLeft(2, '0')).join(':');

  String get hint {
    if (error != null) return error!;
    if (!connected) return '同账号设备未连接。连接恢复后可重新查询。';
    if (waiting) return '正在等待对方回应…';
    return switch (status) {
      InspectionState.INSPECTION_DENIED =>
        '对方未授权。请在对方的「设备与 Harness」中选中「${widget.state.device}」并允许查看。仅执行设备可以授权。',
      InspectionState.INSPECTION_EXPIRED => '状态已过期或对方未回应，请重新查询并检查双方版本。',
      InspectionState.INSPECTION_READY => '最近一次查询结果仅显示 30 秒，不会自动刷新。',
      _ => '仅在对方授权后获取一次状态。查询不会启动模型。',
    };
  }

  String workload(HostWork value) => switch (value) {
    HostWork.WORK_TASK => '本机任务',
    HostWork.WORK_CHAT => '私聊回复',
    HostWork.WORK_GROUP => '群聊回复',
    HostWork.WORK_COLLABORATION => '协作任务',
    HostWork.WORK_INSTALLING => '安装模型',
    HostWork.WORK_IDLE => '空闲',
    _ => '未知',
  };

  Widget detail(String name, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name, style: type(13, color: subtle)),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: type(14, weight: FontWeight.w600, height: 1.35),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final device = current ?? peer;
    final account = widget.state.account;
    final system = {
      device.platform,
      facts?.system ?? '',
      facts?.architecture ?? '',
    }..remove('');
    final info = report;
    final end = until;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(LucideIcons.monitorSmartphone, size: 24, color: teal),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: type(17, weight: FontWeight.w700),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    [
                      if (peer.platform.isNotEmpty) peer.platform,
                      connected ? '同账号在线' : '同账号离线',
                      identity,
                    ].join(' · '),
                    style: type(12, color: subtle),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        detail('操作系统', system.isEmpty ? '未上报' : system.join(' · ')),
        detail(
          '网络',
          facts?.addresses.isNotEmpty == true
              ? facts!.addresses.join(' · ')
              : connected
              ? '同账号在线 · 未上报地址'
              : '离线 · 未上报地址',
        ),
        detail(
          '账号用户',
          account.login.isNotEmpty ? '@${account.login}' : account.name,
        ),
        if (facts?.user.isNotEmpty == true) detail('系统用户', facts!.user),
        if (device.lastSeenAt > 0)
          detail(
            '最近在线',
            DateTime.fromMillisecondsSinceEpoch(
              device.lastSeenAt * 1000,
            ).toString().substring(0, 16),
          ),
        if (widget.state.session.view?.capabilities.harnessManagement == true)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => showHarnessManager(context, widget.state, peer),
              icon: const Icon(LucideIcons.serverCog, size: 16),
              label: const Text('Harness 与智能体'),
            ),
          )
        else
          const SizedBox(height: 16),
        if (supportsInspection) ...[
          const Divider(),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text('对方设备', style: type(14, weight: FontWeight.w700)),
              ),
              TextButton.icon(
                key: const ValueKey('query-host-status'),
                onPressed: !connected || waiting || busy
                    ? null
                    : () => perform(InspectionAction.REQUEST_HOST_STATUS),
                icon: Icon(LucideIcons.refreshCw, size: 15),
                label: Text(
                  waiting
                      ? '查询中'
                      : info == null
                      ? '查询状态'
                      : '重新查询',
                ),
              ),
            ],
          ),
          if (info != null) ...[
            detail(
              '默认模型',
              info.defaultModel.isEmpty
                  ? (info.apiDefault ? '兼容接口' : '本机模型')
                  : info.defaultModel,
            ),
            detail('默认推理方式', info.apiDefault ? '兼容接口' : '本机 GGUF'),
            detail(
              '本机推理',
              info.localReady
                  ? '模型已就绪'
                  : info.localSupported
                  ? '尚未就绪'
                  : '未接入',
            ),
            detail('模型接口', info.apiConfigured ? '已配置' : '未配置'),
            detail('当前工作', workload(info.work)),
            AcpDetails(service: info.hasAcp() ? info.acp : null),
            const SizedBox(height: 6),
          ],
          Text(
            hint,
            style: type(13, color: error != null ? amber : subtle, height: 1.6),
          ),
          if (canShare) ...[
            const SizedBox(height: 21),
            Divider(),
            const SizedBox(height: 16),
            Text('允许对方查看本机', style: type(14, weight: FontWeight.w700)),
            const SizedBox(height: 7),
            Text(
              end == null
                  ? '默认关闭。可为这台设备单独开启 5 分钟。'
                  : '已授权至 ${clock(end)}。关闭此窗口后仍然有效。',
              style: type(13, color: end == null ? subtle : teal, height: 1.6),
            ),
            const SizedBox(height: 14),
            OutlinedButton(
              key: const ValueKey('share-host-status'),
              onPressed: busy
                  ? null
                  : end == null
                  ? (connected ? share : null)
                  : () => perform(InspectionAction.STOP_SHARING_HOST_STATUS),
              child: Text(end == null ? '临时授权' : '停止共享'),
            ),
          ],
        ],
        if (widget.state.directory != null &&
            peer.id != widget.state.localDeviceId) ...[
          const Divider(),
          if (deleteError != null)
            Text(deleteError!, style: type(13, color: danger)),
          TextButton.icon(
            onPressed:
                deleting || !widget.state.directoryReady || current == null
                ? null
                : remove,
            icon: Icon(LucideIcons.trash2, size: 15, color: danger),
            label: Text(
              deleting ? '正在删除…' : '删除设备',
              style: type(14, color: danger),
            ),
          ),
        ],
      ],
    );
  }
}
