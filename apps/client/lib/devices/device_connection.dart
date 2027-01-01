import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart' show NativeTransport;
import 'package:onagents_platform/onagents_platform.dart'
    show DeviceFacts, UnixSyncRpcClient;
import 'package:onagents_ui/onagents_ui.dart';

import '../workspace/controller.dart';
import '../workspace/devices.dart';
import 'topology_model.dart';

/// A directory heartbeat, a shared Harness report and an authenticated reply
/// are independent observations. Only the last one confirms reachability.
class DeviceConnection extends StatefulWidget {
  const DeviceConnection({
    super.key,
    required this.state,
    required this.peer,
    required this.facts,
    required this.hasReport,
    required this.onManage,
    this.probe,
    this.readTransportStatus,
  });

  final WorkspaceController state;
  final AccountDevice peer;
  final DeviceFacts? facts;
  final bool hasReport;
  final VoidCallback? onManage;
  final DeviceReachabilityProbe? probe;
  final Future<Map<String, dynamic>> Function()? readTransportStatus;

  @override
  State<DeviceConnection> createState() => _DeviceConnectionState();
}

class _DeviceConnectionState extends State<DeviceConnection> {
  WorkspaceController get state => widget.state;
  AccountDevice get peer => widget.peer;
  WorkspaceDevice? get target => state.devices
      .where((d) => d.account.id == peer.id && d.account.hostId == peer.hostId)
      .firstOrNull;

  int generation = 0;
  Timer? expiry;
  Timer? heartbeat;
  DeviceProbeResult? result;
  String? route;
  bool busy = false;
  String? source;

  @override
  void initState() {
    super.initState();
    state.addListener(_refresh);
    _watchPresence();
  }

  @override
  void didUpdateWidget(DeviceConnection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != state) {
      oldWidget.state.removeListener(_refresh);
      state.addListener(_refresh);
    }
    if (oldWidget.state != state ||
        oldWidget.peer.id != peer.id ||
        oldWidget.peer.hostId != peer.hostId) {
      _reset();
      _watchPresence();
    }
  }

  void _reset() {
    generation++;
    expiry?.cancel();
    busy = false;
    result = null;
    route = null;
    source = null;
  }

  void _watchPresence() {
    heartbeat?.cancel();
    final until = target?.account.presenceExpiresAt;
    if (until == null || until <= topologyNow()) return;
    heartbeat = Timer(
      DateTime.fromMillisecondsSinceEpoch(
        until * 1000,
      ).difference(DateTime.now()),
      _refresh,
    );
  }

  void _refresh() {
    _watchPresence();
    setState(() {
      if (source != state.localDeviceId ||
          deviceProbeBlocker(state, target) != null) {
        _reset();
      }
    });
  }

  @override
  void dispose() {
    state.removeListener(_refresh);
    heartbeat?.cancel();
    expiry?.cancel();
    super.dispose();
  }

  Future<void> _test() async {
    if (busy || deviceProbeBlocker(state, target) != null) return;
    setState(() {
      _reset();
      source = state.localDeviceId;
      busy = true;
    });
    final run = generation;
    final transport = state.session.transport;
    final probe =
        widget.probe ??
        DeviceReachabilityProbe(
          transport,
          state.account.id,
          localDeviceId: source!,
        );
    bool cancelled() =>
        !mounted ||
        run != generation ||
        source != state.localDeviceId ||
        deviceProbeBlocker(state, target) != null;
    final response = await probe.check(peer.deepCopy(), isCancelled: cancelled);
    if (!mounted || run != generation) return;
    if (cancelled() || response.outcome == DeviceProbeOutcome.cancelled) {
      setState(_reset);
      return;
    }
    setState(() {
      busy = false;
      result = response;
    });
    expiry = Timer(const Duration(seconds: 30), () => setState(_reset));
    if (response.outcome != DeviceProbeOutcome.reachable) return;
    // Read the latest confirmed receipt route only after a successful probe.
    final injected = widget.readTransportStatus;
    if (injected == null &&
        (transport is! NativeTransport || !transport.usesLocalSocket)) {
      return;
    }
    try {
      final read =
          injected ??
          UnixSyncRpcClient(timeout: const Duration(seconds: 3)).status;
      final data = await read();
      if (cancelled()) return;
      final status = TopologyTransportStatus.parse(data, source!);
      setState(() => route = status.routes[peer.id]);
    } catch (_) {
      // Unsupported diagnostic RPC leaves the path unknown, even on success.
    }
  }

  @override
  Widget build(BuildContext context) {
    final device = target;
    final current = device?.account ?? peer;
    final blocker = deviceProbeBlocker(state, device);
    final online = device?.online == true;
    final presence = device == null || !state.directoryReady
        ? '待同步'
        : online
        ? '在线'
        : device.sleepReported
        ? '休眠'
        : '离线';
    final outcome = blocker == null ? result?.outcome : null;
    final confirmed = outcome == DeviceProbeOutcome.reachable;
    final (title, reason, color) = switch (outcome) {
      _ when blocker != null => (
        presence == '离线' || presence == '休眠' ? '设备$presence' : '暂不可检测',
        blocker,
        subtle,
      ),
      _ when busy => ('连接中', '正在等待对方设备的加密回执。', accent),
      DeviceProbeOutcome.reachable => (
        '已连接',
        '已收到对方设备的签名回执。检测结果保留 30 秒。',
        teal,
      ),
      DeviceProbeOutcome.timeout => (
        '连接超时',
        '设备有在线心跳，但未在时限内回复。请检查对端网络和休眠状态。',
        amber,
      ),
      DeviceProbeOutcome.unavailableRoute => (
        '连接失败',
        '设备路由不可用，请刷新设备目录后重试。',
        danger,
      ),
      DeviceProbeOutcome.failed => ('连接失败', '本机服务未完成探测，请检查服务后重试。', danger),
      _ => ('待检测', '设备已在线，测试连接可确认双方能否收发消息。', subtle),
    };
    final summary = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            title,
            style: type(24, weight: FontWeight.w700, color: color),
          ),
        ),
        const SizedBox(height: 8),
        Text(reason, style: type(14, color: subtle, height: 1.55)),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            FilledButton.icon(
              onPressed: blocker == null && !busy ? _test : null,
              icon: const Icon(LucideIcons.activity, size: 17),
              label: const Text('测试连接'),
            ),
            OutlinedButton(
              onPressed: widget.onManage,
              child: const Text('管理设备'),
            ),
          ],
        ),
      ],
    );
    final facts = widget.facts;
    final account = state.account;
    final system = {
      current.platform,
      facts?.system ?? '',
      facts?.architecture ?? '',
    }..remove('');
    final ips = facts?.addresses ?? const <String>[];
    final platform = current.platform.toLowerCase();
    final mobile = ['ios', 'android', 'ohos', 'harmony'].any(platform.contains);
    final harness = !online
        ? null
        : widget.hasReport
        ? '可用'
        : switch (current.activity) {
            DeviceActivity.ACTIVITY_BUSY => '忙碌',
            DeviceActivity.ACTIVITY_IDLE => '空闲',
            _ => null,
          };
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.circle, size: 10, color: online ? teal : subtle),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                current.name.isEmpty ? '未获取' : current.name,
                style: type(18, weight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 8),
            Text(presence, style: type(13, color: online ? teal : subtle)),
            const SizedBox(width: 8),
            Icon(
              mobile ? LucideIcons.smartphone : LucideIcons.monitor,
              size: 19,
              color: subtle,
            ),
          ],
        ),
        const Divider(height: 24),
        _field('Harness 状态', harness),
        _field(
          '通信路径',
          confirmed
              ? switch (route) {
                  'iroh' => 'iroh 加密连接',
                  _ => null,
                }
              : null,
        ),
        _field(
          '往返延迟',
          confirmed ? '约 ${result!.elapsed.inMilliseconds} ms' : null,
        ),
        _field(
          '最后在线',
          current.lastSeenAt > 0
              ? DateTime.fromMillisecondsSinceEpoch(
                  current.lastSeenAt * 1000,
                ).toString().substring(0, 19)
              : null,
        ),
        const Divider(height: 20),
        _field(
          '所属账号',
          account.verifiedEmail ??
              (account.login.isNotEmpty ? '@${account.login}' : account.id),
        ),
        _field('设备所有者', facts?.user),
        _field('操作系统', system.join(' · ')),
        _field('设备域名', facts?.hostname, copy: true),
        _field(
          'IPv4',
          ips.where((ip) => !ip.contains(':')).join('\n'),
          copy: true,
        ),
        _field(
          'IPv6',
          ips.where((ip) => ip.contains(':')).join('\n'),
          copy: true,
        ),
        _field('设备 ID', current.id, copy: true),
        _field('证书指纹', current.hostId, copy: true),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 660 ||
            MediaQuery.textScalerOf(context).scale(14) > 21) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [summary, const SizedBox(height: 24), details],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 2, child: summary),
            const SizedBox(width: 32),
            Expanded(flex: 3, child: details),
          ],
        );
      },
    );
  }

  Widget _field(String label, String? value, {bool copy = false}) {
    final missing = value == null || value.isEmpty;
    final name = Text(label, style: type(13, color: subtle));
    final content = Row(
      children: [
        Expanded(
          child: Text(
            missing ? '未获取' : value,
            style: type(14, color: missing ? subtle : ink),
          ),
        ),
        if (copy && !missing)
          IconButton(
            tooltip: '复制$label',
            icon: const Icon(LucideIcons.copy, size: 16),
            onPressed: () async {
              String message;
              try {
                await Clipboard.setData(ClipboardData(text: value));
                message = '已复制$label';
              } on PlatformException {
                message = '未能复制$label，请重试。';
              }
              if (mounted) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(message)));
              }
            },
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = MediaQuery.textScalerOf(context).scale(102);
          if (constraints.maxWidth - width < 188) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [name, content],
            );
          }
          return Row(
            children: [
              SizedBox(width: width, child: name),
              Expanded(child: content),
            ],
          );
        },
      ),
    );
  }
}
