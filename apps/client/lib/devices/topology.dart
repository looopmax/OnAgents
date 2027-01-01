import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_platform/native.dart' show NativeTransport;
import 'package:onagents_ui/onagents_ui.dart';

import '../settings/host_inspection.dart';
import '../workspace/controller.dart';
import 'metrics.dart';
import 'topology_model.dart';
import 'topology_painter.dart';

enum TopologyDisplayMode { graph, list, metrics }

enum _Filter { all, online, offline, verified }

typedef _Resources = ({String cpu, String memory, String disk});

Future<void> showDeviceTopology(
  BuildContext context,
  WorkspaceController state,
) => Navigator.of(context).push(
  MaterialPageRoute<void>(builder: (_) => DeviceTopologyPage(state: state)),
);

class DeviceTopologyPage extends StatefulWidget {
  const DeviceTopologyPage({
    super.key,
    required this.state,
    this.embedded = false,
    this.deviceProbe,
    this.readTransportStatus,
    this.coordinatorProbe,
    this.initialTargetId,
    this.initialMode = TopologyDisplayMode.graph,
  });

  final WorkspaceController state;
  final bool embedded;
  final DeviceReachabilityProbe? deviceProbe;
  final Future<Map<String, dynamic>> Function()? readTransportStatus;
  final CoordinatorProbe? coordinatorProbe;
  final String? initialTargetId;
  final TopologyDisplayMode initialMode;

  @override
  State<DeviceTopologyPage> createState() => _DeviceTopologyPageState();
}

class _DeviceEntry {
  bool busy = false;
  DeviceProbeResult? result;
  String? notice;
  DateTime? checkedAt;
  Timer? timer;

  bool get hasActive => busy || result != null || (notice?.isNotEmpty ?? false);

  void clear() {
    timer?.cancel();
    timer = null;
    result = null;
    notice = null;
    checkedAt = null;
  }

  void dispose() {
    timer?.cancel();
  }
}

class _EdgeSpec {
  const _EdgeSpec({
    required this.id,
    required this.fromId,
    required this.toId,
    required this.view,
    required this.bend,
    required this.selected,
    required this.dimmed,
    required this.showPill,
  });

  final String id, fromId, toId;
  final TopologyEdgeView view;
  final double bend;
  final bool selected, dimmed, showPill;
}

class _DeviceTopologyPageState extends State<DeviceTopologyPage> {
  WorkspaceController get state => widget.state;

  CoordinatorProbe? _coordinatorProbe;
  bool _ownsCoordinatorProbe = false;
  late TopologyDisplayMode _mode;
  String? _targetId;
  bool _viewingLocal = false;
  bool _resources = true;
  final _fullscreen = OverlayPortalController();
  bool get _expanded => _fullscreen.isShowing;

  void _toggleFullscreen() {
    _fullscreen.toggle();
    setState(() {});
  }

  _Filter _filter = _Filter.all;
  final _search = TextEditingController();

  bool get _overview => !_viewingLocal && _targetId == null;

  TopologyTransportStatus? _transportStatus;
  bool _readingTransport = false;

  Future<void> _refreshTransport() async {
    if (_readingTransport || !mounted) return;
    final owner = state;
    final localId = owner.localDeviceId;
    final transport = owner.session.transport;
    final injected = widget.readTransportStatus;
    if (injected == null &&
        (transport is! NativeTransport || !transport.usesLocalSocket)) {
      return;
    }
    _readingTransport = true;
    TopologyTransportStatus? next;
    try {
      if (owner.session.online && localId.isNotEmpty) {
        final read =
            injected ??
            UnixSyncRpcClient(timeout: const Duration(seconds: 3)).status;
        next = TopologyTransportStatus.parse(await read(), localId);
      }
    } catch (_) {
      // Older hosts can lack the diagnostic endpoint. Never retain stale success.
    } finally {
      _readingTransport = false;
    }
    if (!mounted || owner != state) return;
    setState(
      () => _transportStatus =
          owner.session.online && localId == state.localDeviceId ? next : null,
    );
  }

  bool _irohReady(TopologyNode node) {
    if (!state.session.online || !state.directoryReady || !node.accountOnline) {
      return false;
    }
    return _transportStatus?.irohReady?.contains(node.account?.id) ?? false;
  }

  bool _verified(TopologyNode node) =>
      _deviceEntries[node.id]?.result?.outcome == DeviceProbeOutcome.reachable;

  _Resources _measure(TopologyNode node) {
    final view = node.isLocal && state.session.online
        ? state.session.view
        : null;
    final model = view?.hasLocalModel() == true
        ? view!.localModel
        : view?.model;
    final arch = view?.device.architecture ?? '';
    String size(int? mib) => mib == null || mib <= 0
        ? '—'
        : mib < 1024
        ? '$mib MiB'
        : '${(mib / 1024).toStringAsFixed(1)} GiB';
    return (
      cpu: arch.isEmpty ? '—' : arch,
      memory: size(model?.memoryMib),
      disk: size(model?.diskMib),
    );
  }

  void _select(TopologyNode node) => setState(() {
    _viewingLocal = node.isLocal;
    _targetId = node.isLocal ? null : node.id;
    _fullscreen.hide();
  });

  final _deviceEntries = <String, _DeviceEntry>{};
  final _deviceRunIds = <String, int>{};
  int _deviceEpoch = 0;
  int _coordinatorRunId = 0;
  bool _coordinatorBusy = false;
  CoordinatorProbeResult? _coordinatorResult;
  String? _coordinatorNotice;
  DateTime? _coordinatorCheckedAt;
  Timer? _coordinatorTimer;

  bool _checkingAll = false;
  int _checkAllDone = 0, _checkAllTotal = 0;
  int _cancelEpoch = 0;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _targetId = widget.initialTargetId;
    if (widget.coordinatorProbe != null) {
      _coordinatorProbe = widget.coordinatorProbe;
    } else if (state.auth is GitHubLogin) {
      _coordinatorProbe = CoordinatorProbe.fromLogin(
        state.auth! as GitHubLogin,
        state.account.id,
      );
      _ownsCoordinatorProbe = true;
    }
    unawaited(_refreshTransport());
    _tick = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) {
        setState(() {});
        unawaited(_refreshTransport());
      }
    });
  }

  @override
  void didUpdateWidget(DeviceTopologyPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state ||
        oldWidget.state.account.id != widget.state.account.id) {
      _coordinatorTimer?.cancel();
      for (final entry in _deviceEntries.values) {
        entry.dispose();
      }
      _transportStatus = null;
      _deviceEntries.clear();
      _deviceRunIds.clear();
      _deviceEpoch++;
      _coordinatorRunId++;
      _coordinatorBusy = false;
      _coordinatorResult = null;
      _coordinatorNotice = null;
      _coordinatorCheckedAt = null;
      _checkingAll = false;
      _cancelEpoch++;
      _targetId = widget.initialTargetId;
      _viewingLocal = false;
      _search.clear();
      _filter = _Filter.all;
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _coordinatorTimer?.cancel();
    for (final entry in _deviceEntries.values) {
      entry.dispose();
    }
    _search.dispose();
    if (_ownsCoordinatorProbe) _coordinatorProbe?.close();
    super.dispose();
  }

  DeviceReachabilityProbe get _deviceProbe =>
      widget.deviceProbe ??
      DeviceReachabilityProbe(
        state.session.transport,
        state.account.id,
        localDeviceId: state.localDeviceId,
      );

  String _effectiveTargetId(TopologyData data) {
    final id = _targetId;
    if (id == topologyCoordinatorId || data.peers.any((p) => p.id == id)) {
      return id!;
    }
    return data.peers.where((n) => n.accountOnline).firstOrNull?.id ??
        data.peers.firstOrNull?.id ??
        topologyCoordinatorId;
  }

  _DeviceEntry _entry(String nodeId) =>
      _deviceEntries.putIfAbsent(nodeId, _DeviceEntry.new);

  void _scheduleDeviceExpiry(String nodeId, _DeviceEntry entry) {
    entry.timer?.cancel();
    entry.timer = Timer(const Duration(seconds: 30), () {
      if (!mounted || entry.busy) return;
      setState(() => entry.clear());
    });
  }

  Future<void> _runDevice(String nodeId) async {
    final data = TopologyData.fromState(state);
    final node = data.nodeById(nodeId);
    final wd = node?.device;
    final blocker = deviceProbeBlocker(state, wd, at: data.now);
    final runId = (_deviceRunIds[nodeId] ?? 0) + 1;
    _deviceRunIds[nodeId] = runId;
    final epoch = _deviceEpoch;
    final entry = _entry(nodeId);
    entry.timer?.cancel();

    if (blocker != null || wd == null) {
      if (!mounted) return;
      setState(() {
        entry
          ..busy = false
          ..result = null
          ..notice = blocker ?? '目标设备不可用'
          ..checkedAt = DateTime.now();
      });
      _scheduleDeviceExpiry(nodeId, entry);
      return;
    }

    final pinned = wd.account.deepCopy();
    setState(() {
      entry
        ..busy = true
        ..result = null
        ..notice = null
        ..checkedAt = null;
    });

    final result = await _deviceProbe.check(
      pinned,
      isCancelled: () =>
          !mounted ||
          _deviceEpoch != epoch ||
          _deviceRunIds[nodeId] != runId ||
          !state.session.online ||
          !state.accountDevices.any(
            (d) => d.id == pinned.id && d.hostId == pinned.hostId,
          ),
    );
    if (!mounted || _deviceRunIds[nodeId] != runId) return;

    unawaited(_refreshTransport());
    if (result.outcome == DeviceProbeOutcome.cancelled) {
      setState(() => entry.busy = false);
      return;
    }
    setState(() {
      entry.busy = false;
      entry.checkedAt = DateTime.now();
      if (result.outcome == DeviceProbeOutcome.reachable ||
          result.outcome == DeviceProbeOutcome.timeout) {
        entry
          ..result = result
          ..notice = null;
      } else if (result.outcome == DeviceProbeOutcome.unavailableRoute) {
        entry
          ..result = null
          ..notice = '未发起探测：设备目录显示对方心跳离线、目录未同步或路由已变化。';
      } else {
        entry
          ..result = null
          ..notice = '本机服务未确认本次探测，请检查本机连接后重试。';
      }
    });
    _scheduleDeviceExpiry(nodeId, entry);
  }

  Future<void> _runCoordinator() async {
    final probe = _coordinatorProbe;
    final runId = ++_coordinatorRunId;
    final epoch = _cancelEpoch;
    _coordinatorTimer?.cancel();
    if (probe == null) {
      if (!mounted) return;
      setState(() {
        _coordinatorBusy = false;
        _coordinatorResult = null;
        _coordinatorNotice = '当前登录环境未提供 Coordinator 网络检查。';
        _coordinatorCheckedAt = DateTime.now();
      });
      return;
    }
    setState(() {
      _coordinatorBusy = true;
      _coordinatorResult = null;
      _coordinatorNotice = null;
    });
    final result = await probe.check(
      isCancelled: () =>
          !mounted || _coordinatorRunId != runId || _cancelEpoch != epoch,
    );
    if (!mounted || _coordinatorRunId != runId) return;
    if (result == null) {
      setState(() => _coordinatorBusy = false);
      return;
    }
    setState(() {
      _coordinatorBusy = false;
      _coordinatorResult = result;
      _coordinatorNotice = null;
      _coordinatorCheckedAt = result.checkedAt;
    });
    _coordinatorTimer = Timer(const Duration(seconds: 30), () {
      if (!mounted) return;
      setState(() {
        _coordinatorResult = null;
        _coordinatorNotice = null;
        _coordinatorCheckedAt = null;
      });
    });
  }

  Future<void> _runAll() async {
    if (_checkingAll) return;
    final epoch = ++_cancelEpoch;
    final data = TopologyData.fromState(state);
    setState(() {
      _checkingAll = true;
      _checkAllDone = 0;
      _checkAllTotal = data.peers.length + 1;
    });
    await _runCoordinator();
    if (!mounted || _cancelEpoch != epoch) return;
    setState(() => _checkAllDone++);
    for (final node in data.peers) {
      if (!mounted || _cancelEpoch != epoch) return;
      await _runDevice(node.id);
      if (!mounted || _cancelEpoch != epoch) return;
      setState(() => _checkAllDone++);
    }
    if (mounted && _cancelEpoch == epoch) {
      setState(() => _checkingAll = false);
    }
  }

  void _stopAll() {
    setState(() {
      _cancelEpoch++;
      _deviceEpoch++;
      _coordinatorRunId++;
      _checkingAll = false;
      for (final entry in _deviceEntries.values) {
        entry.busy = false;
      }
      _coordinatorBusy = false;
    });
  }

  static String formatDuration(Duration value) {
    final ms = value.inMilliseconds;
    if (ms < 1000) return '$ms ms';
    return '${(ms / 1000).toStringAsFixed(1)} 秒';
  }

  static String formatClock(DateTime value) => [
    value.hour,
    value.minute,
    value.second,
  ].map((n) => n.toString().padLeft(2, '0')).join(':');

  Color _toneColor(TopologyEdgeTone tone) => switch (tone) {
    TopologyEdgeTone.probeOk => teal,
    TopologyEdgeTone.linkOk => forest,
    TopologyEdgeTone.heartbeatOk => subtle,
    TopologyEdgeTone.warning => amber,
    TopologyEdgeTone.muted => muted,
    TopologyEdgeTone.busy => accent,
  };

  IconData _iconForNode(TopologyNode node) {
    if (node.isCoordinatorService) return LucideIcons.cloud;
    return switch (node.platformIconKey) {
      'phone' => LucideIcons.smartphone,
      'laptop' => LucideIcons.laptop,
      _ => LucideIcons.monitor,
    };
  }

  Color _nodeAccent(TopologyNode node, TopologyData data) {
    if (node.isCoordinatorService) {
      return _toneColor(
        coordinatorEdgeView(
          targetNodeId: node.id,
          busy: _coordinatorBusy,
          enabled: _coordinatorProbe != null,
          result: _coordinatorResult,
          notice: _coordinatorNotice,
        ).tone,
      );
    }
    if (node.isLocal) return state.session.online ? teal : muted;
    if (node.accountOnline) return teal;
    if (node.sleepReported || node.syncPending) return amber;
    return muted;
  }

  List<_EdgeSpec> _edgeSpecs(TopologyData data, String targetId) {
    final specs = <_EdgeSpec>[];
    for (final node in data.peers) {
      final selected = !_viewingLocal && targetId == node.id;
      final dimmed = !_overview && !_viewingLocal && !selected;
      final entry = _deviceEntries[node.id];
      final live = liveEdgeView(
        node,
        sessionOnline: data.sessionOnline,
        directoryReady: data.directoryReady,
        busy: entry?.busy == true,
        result: entry?.result,
        notice: entry?.notice,
      );
      if (node.account != null) {
        specs.add(
          _EdgeSpec(
            id: 'live:${node.id}',
            fromId: topologyLocalId,
            toId: node.id,
            view: _irohReady(node) && live.tone == TopologyEdgeTone.heartbeatOk
                ? TopologyEdgeView(
                    kind: live.kind,
                    targetNodeId: node.id,
                    tone: TopologyEdgeTone.linkOk,
                    lineStyle: TopologyLineStyle.solid,
                    shortLabel: 'iroh 就绪',
                    detailLabel: '本机 Host 报告iroh 就绪',
                  )
                : live,
            bend: 0,
            selected: !_overview && selected,
            dimmed: dimmed,
            showPill: (!_overview && selected) || (entry?.hasActive ?? false),
          ),
        );
      }
    }
    final coordSelected = !_viewingLocal && targetId == topologyCoordinatorId;
    final coordEntryActive =
        _coordinatorBusy ||
        _coordinatorResult != null ||
        (_coordinatorNotice?.isNotEmpty ?? false);
    specs.add(
      _EdgeSpec(
        id: 'coordinator',
        fromId: topologyLocalId,
        toId: topologyCoordinatorId,
        view: coordinatorEdgeView(
          targetNodeId: topologyCoordinatorId,
          busy: _coordinatorBusy,
          enabled: _coordinatorProbe != null,
          result: _coordinatorResult,
          notice: _coordinatorNotice,
        ),
        bend: 0,
        selected: coordSelected,
        dimmed: !_overview && !_viewingLocal && !coordSelected,
        showPill: coordSelected || coordEntryActive,
      ),
    );
    return specs;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state,
    builder: (context, _) {
      final data = TopologyData.fromState(state);
      final targetId = _effectiveTargetId(data);
      final targetNode = data.nodeById(targetId) ?? data.coordinator;
      final query = _search.text.trim().toLowerCase();
      final visible = data.peers.where((p) {
        if (!'${p.name} ${p.platform}'.toLowerCase().contains(query)) {
          return false;
        }
        return switch (_filter) {
          _Filter.all => true,
          _Filter.online => p.accountOnline,
          _Filter.offline => !p.accountOnline && !p.syncPending,
          _Filter.verified => _verified(p),
        };
      }).toList();
      final specs = _edgeSpecs(data, targetId)
          .where(
            (s) =>
                s.toId == topologyCoordinatorId ||
                visible.any((n) => n.id == s.toId),
          )
          .toList();
      final content = LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 900;
          final scale = MediaQuery.textScalerOf(
            context,
          ).scale(1).clamp(1.0, 2.5);
          final graph = _buildGraphCard(data, targetId, specs, visible);
          final inspector = _buildInspector(data, targetNode, targetId);
          final padding = widget.embedded
              ? EdgeInsets.zero
              : EdgeInsets.all(wide ? 24 : 16);
          if (wide && box.maxHeight >= 500 && scale <= 1.3) {
            return Padding(
              padding: padding,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: graph),
                  if (!_expanded) ...[
                    const SizedBox(width: 16),
                    SizedBox(
                      width: (box.maxWidth * .31).clamp(312.0, 430.0),
                      child: SingleChildScrollView(
                        key: ValueKey((_viewingLocal, _targetId)),
                        child: inspector,
                      ),
                    ),
                  ],
                ],
              ),
            );
          }
          return SingleChildScrollView(
            padding: padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height:
                      (_expanded
                          ? math.max(550.0, box.maxHeight - padding.vertical)
                          : box.maxHeight < 480
                          ? 408.0
                          : 540.0) +
                      (scale - 1) * 370,
                  child: graph,
                ),
                if (!_expanded) ...[const SizedBox(height: 16), inspector],
              ],
            ),
          );
        },
      );
      final page = widget.embedded
          ? Material(type: MaterialType.transparency, child: content)
          : Scaffold(
              appBar: AppBar(
                title: const Text('网络拓扑'),
                elevation: 0,
                scrolledUnderElevation: 0,
              ),
              body: SafeArea(child: content),
            );
      return OverlayPortal.targetsRootOverlay(
        controller: _fullscreen,
        overlayChildBuilder: (context) => Positioned.fill(
          child: Material(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: SafeArea(child: content),
          ),
        ),
        child: _expanded ? const SizedBox.expand() : page,
      );
    },
  );

  Widget _overviewPanel(TopologyData data) {
    final peers = data.peers;
    final total = peers.length;
    final count = state.book.harnessCount;
    final available = state.book.availableHarnesses.length;
    final direct = data.directoryReady && _transportStatus?.irohReady != null
        ? peers.where(_irohReady).length
        : null;
    String ratio(int? n) => n == null ? '—' : '$n / $total';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text('全网连接概览', style: type(17, weight: FontWeight.w700)),
        ),
        const SizedBox(height: 4),
        Text(
          '本机以外的 $total 台设备 · ${data.localConnectionSummary}',
          style: type(13, color: subtle),
        ),
        const SizedBox(height: 16),
        DeviceMetrics([
          (
            label: '设备心跳在线',
            value: ratio(
              data.directoryReady
                  ? peers.where((n) => n.accountOnline).length
                  : null,
            ),
            color: data.directoryReady ? forest : muted,
          ),
          (
            label: '实测双向可达',
            value: ratio(peers.where(_verified).length),
            color: teal,
          ),
          (
            label: 'iroh 就绪',
            value: ratio(direct),
            color: direct == null ? muted : accent,
          ),
        ]),
        const SizedBox(height: 8),
        Text('双向结果保留 30 秒。— 表示未上报。', style: type(11, color: subtle)),
        const Divider(height: 30),
        Text('本机 Harness', style: type(14, weight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text(
          count == 0 || !data.sessionOnline
              ? '尚未获取统计'
              : '共 $count 个 · 外部可用 $available 个',
          style: type(13, color: body),
        ),
        Text(
          '本机智能体 ${state.book.agents.length} 个',
          style: type(12, color: subtle),
        ),
        const Divider(height: 30),
      ],
    );
  }

  Widget _toolbar(TopologyData data, int visibleCount) {
    final modes = SegmentedButton<TopologyDisplayMode>(
      key: const ValueKey('topology-view-mode'),
      showSelectedIcon: false,
      segments: const [
        ButtonSegment(value: TopologyDisplayMode.graph, label: Text('拓扑图')),
        ButtonSegment(value: TopologyDisplayMode.list, label: Text('列表')),
        ButtonSegment(value: TopologyDisplayMode.metrics, label: Text('指标')),
      ],
      selected: {_mode},
      onSelectionChanged: (value) => setState(() => _mode = value.first),
      style: const ButtonStyle(
        visualDensity: VisualDensity.compact,
        padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
      ),
    );
    final actions = Wrap(
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (_mode == TopologyDisplayMode.graph)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('资源', style: type(12, color: body)),
              Transform.scale(
                scale: .76,
                child: Switch(
                  key: const ValueKey('topology-resources'),
                  value: _resources,
                  onChanged: (v) => setState(() => _resources = v),
                ),
              ),
            ],
          ),
        if (_checkingAll ||
            _coordinatorBusy ||
            _deviceEntries.values.any((e) => e.busy))
          TextButton(
            key: const ValueKey('topology-stop-check'),
            onPressed: _stopAll,
            child: const Text('停止'),
          )
        else
          TextButton.icon(
            key: const ValueKey('topology-check-all'),
            onPressed: _runAll,
            icon: Icon(LucideIcons.refreshCw, size: 15),
            label: const Text('全部检查'),
          ),
      ],
    );
    final fullscreen = IconButton(
      tooltip: _expanded ? '退出全屏' : '全屏',
      icon: Icon(_expanded ? Icons.fullscreen_exit : Icons.fullscreen),
      onPressed: _toggleFullscreen,
    );
    final search = Row(
      children: [
        Expanded(
          child: TextField(
            controller: _search,
            key: const ValueKey('topology-search'),
            style: type(13),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              isDense: true,
              hintText: '搜索设备或平台',
              prefixIcon: const Icon(Icons.search, size: 18),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close, size: 16),
                      onPressed: () => setState(_search.clear),
                    ),
              contentPadding: const EdgeInsets.symmetric(vertical: 9),
              constraints: const BoxConstraints(minHeight: 36),
              prefixIconConstraints: const BoxConstraints(minWidth: 34),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: line),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        PopupMenuButton<_Filter>(
          tooltip: '筛选设备',
          initialValue: _filter,
          onSelected: (f) => setState(() => _filter = f),
          itemBuilder: (_) => [
            for (final f in _Filter.values)
              PopupMenuItem(
                value: f,
                child: Text(['全部设备', '心跳在线', '离线或休眠', '实测可达'][f.index]),
              ),
          ],
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.filter_list,
                  size: 18,
                  color: _filter == _Filter.all ? subtle : forest,
                ),
                Text(
                  ' $visibleCount/${data.peers.length}',
                  style: type(12, color: body),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth >= 700 &&
            MediaQuery.textScalerOf(context).scale(1) <= 1.1) {
          return Row(
            children: [
              modes,
              const SizedBox(width: 14),
              actions,
              const SizedBox(width: 14),
              Expanded(child: search),
              fullscreen,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 5,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                modes,
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [actions, fullscreen],
                ),
              ],
            ),
            const SizedBox(height: 6),
            search,
          ],
        );
      },
    );
  }

  Widget _buildGraphCard(
    TopologyData data,
    String targetId,
    List<_EdgeSpec> specs,
    List<TopologyNode> peers,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: line),
      ),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _toolbar(data, peers.length),
          const SizedBox(height: 10),
          Expanded(
            child: _mode == TopologyDisplayMode.graph
                ? _TopologyGraphCanvas(
                    data: data,
                    specs: specs,
                    iconForNode: _iconForNode,
                    accentForNode: (node) => _nodeAccent(node, data),
                    onNodeTap: _select,
                    peers: peers,
                    measure: _resources ? _measure : null,
                    localSelected: _viewingLocal,
                  )
                : _buildNodeList(data, targetId, peers),
          ),
          const SizedBox(height: 8),
          if (_mode == TopologyDisplayMode.graph)
            _buildLegend()
          else if (_mode == TopologyDisplayMode.metrics)
            Text(
              'CPU 显示架构，内存和磁盘显示可用容量。— 表示设备未上报。',
              style: type(11, color: subtle),
            ),
        ],
      ),
    );
  }

  Widget _buildLegend() {
    Widget item(TopologyLineStyle style, Color color, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TopologyLineSample(style: style, color: color),
        const SizedBox(width: 5),
        Flexible(
          child: Text(label, style: type(11, color: subtle), maxLines: 2),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 14,
          runSpacing: 5,
          children: [
            item(TopologyLineStyle.dashed, subtle, '未实测'),
            item(TopologyLineStyle.solid, teal, '实测可达'),
            item(TopologyLineStyle.solid, forest, 'iroh 就绪'),
            item(TopologyLineStyle.dotted, muted, '离线'),
            item(TopologyLineStyle.dashDot, muted, 'Coordinator HTTPS'),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          '仅显示本机到其他节点的连接。CPU 为架构，内存和磁盘为可用容量。',
          style: type(11, color: subtle, height: 1.5),
        ),
      ],
    );
  }

  Widget _buildNodeList(
    TopologyData data,
    String targetId,
    List<TopologyNode> peers,
  ) {
    final nodes = [
      data.local,
      if (_mode == TopologyDisplayMode.list) data.coordinator,
      ...peers,
    ];
    return ListView.separated(
      key: const ValueKey('topology-node-list'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: nodes.length,
      separatorBuilder: (_, _) => Divider(height: 1, color: line),
      itemBuilder: (context, index) {
        final node = nodes[index];
        final selected = !node.isLocal && !_viewingLocal && node.id == targetId;
        final subtitle = [...node.roleLabels, node.statusLabel].join(' · ');
        final blocker = node.device != null
            ? deviceProbeBlocker(state, node.device, at: data.now)
            : null;
        final entry = _deviceEntries[node.id];
        final canQuickProbe = !node.isLocal && node.isCoordinatorService
            ? _coordinatorProbe != null && !_coordinatorBusy && !_checkingAll
            : !node.isLocal &&
                  blocker == null &&
                  entry?.busy != true &&
                  !_checkingAll;

        return Material(
          color: selected ? tint : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            key: ValueKey('topology-list-node-${node.id}'),
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              if (node.isLocal) {
                setState(() => _viewingLocal = true);
              } else {
                setState(() {
                  _viewingLocal = false;
                  _targetId = node.id;
                });
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: surface,
                    child: Icon(
                      _iconForNode(node),
                      size: 17,
                      color: _nodeAccent(node, data),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          node.label,
                          style: type(13, weight: FontWeight.w600),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (_mode == TopologyDisplayMode.metrics)
                          _resourceRow(_measure(node)),
                        Text(
                          subtitle,
                          style: type(11, color: subtle),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (!node.isLocal)
                    IconButton(
                      key: ValueKey('topology-list-probe-${node.id}'),
                      tooltip: node.isCoordinatorService
                          ? '检查到 Coordinator 的可达性'
                          : '检查到 ${node.label} 的可达性',
                      onPressed: canQuickProbe
                          ? () {
                              setState(() {
                                _viewingLocal = false;
                                _targetId = node.id;
                              });
                              if (node.isCoordinatorService) {
                                unawaited(_runCoordinator());
                              } else {
                                unawaited(_runDevice(node.id));
                              }
                            }
                          : null,
                      icon: Icon(
                        node.isCoordinatorService && _coordinatorBusy ||
                                (entry?.busy == true)
                            ? LucideIcons.clock
                            : LucideIcons.play,
                        size: 17,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildInspector(
    TopologyData data,
    TopologyNode targetNode,
    String targetId,
  ) {
    return Container(
      key: const ValueKey('topology-inspector'),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: line),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_overview)
            _overviewPanel(data)
          else ...[
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.arrow_back, size: 16),
                label: const Text('全网连接概览'),
                onPressed: () => setState(() {
                  _targetId = null;
                  _viewingLocal = false;
                }),
              ),
            ),
            if (_viewingLocal || !targetNode.isCoordinatorService) ...[
              if (!_viewingLocal)
                Text(
                  targetNode.label,
                  style: type(16, weight: FontWeight.w700),
                ),
              const SizedBox(height: 10),
              _resourceRow(_measure(_viewingLocal ? data.local : targetNode)),
              const SizedBox(height: 10),
            ],
          ],
          if (_viewingLocal)
            _buildLocalDetail(data)
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildCheckHeader(),
                if (_overview) ...[
                  const SizedBox(height: 8),
                  _buildEndpointSelectors(data, targetId),
                ],
                const SizedBox(height: 12),
                if (targetNode.isCoordinatorService)
                  ..._buildCoordinatorRoutes(targetNode)
                else
                  ..._buildDeviceRoutes(data, targetNode, targetId),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildCheckHeader() => Row(
    children: [
      IconButton(
        key: const ValueKey('topology-summary-coordinator'),
        tooltip: '选择 Coordinator',
        onPressed: () => setState(() {
          _targetId = topologyCoordinatorId;
          _viewingLocal = false;
        }),
        icon: Icon(LucideIcons.cloud, size: 17, color: accent),
      ),
      Expanded(
        child: Text('可达性检查', style: type(15, weight: FontWeight.w700)),
      ),
      if (_checkingAll)
        Flexible(
          child: Text(
            '已检查 $_checkAllDone / $_checkAllTotal',
            style: type(12, color: accent, weight: FontWeight.w600),
          ),
        ),
    ],
  );

  Widget _buildEndpointSelectors(TopologyData data, String targetId) {
    final items = <DropdownMenuItem<String>>[
      const DropdownMenuItem(
        value: topologyCoordinatorId,
        child: Text(
          'Coordinator（云端协调服务）',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      for (final node in data.peers)
        DropdownMenuItem(
          value: node.id,
          child: Text(
            '${node.label} · ${node.statusLabel}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            SizedBox(
              width: 34,
              child: Text('从', style: type(12, color: subtle)),
            ),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: line),
                ),
                child: Row(
                  children: [
                    Icon(_iconForNode(data.local), size: 15, color: accent),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        '${data.local.name}（本机）',
                        style: type(13, weight: FontWeight.w500),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: 34,
              child: Text('到', style: type(12, color: subtle)),
            ),
            Expanded(
              child: InputDecorator(
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    key: const ValueKey('topology-target-dropdown'),
                    value: targetId,
                    isExpanded: true,
                    items: items,
                    style: type(13, color: ink),
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() {
                        _viewingLocal = false;
                        _targetId = value;
                      });
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _routeBox({
    required String title,
    required TopologyEdgeTone tone,
    required String headline,
    required String detail,
    String? footnote,
    String? badgeKey,
  }) {
    final color = _toneColor(tone);
    return Container(
      key: badgeKey != null ? ValueKey(badgeKey) : null,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: tone == TopologyEdgeTone.probeOk ? teal.withAlpha(110) : line,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: type(12, color: subtle, weight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Dot(color, size: 8),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  headline,
                  style: type(14, color: color, weight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(detail, style: type(12, color: body, height: 1.5)),
          if (footnote != null && footnote.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(footnote, style: type(11, color: subtle, height: 1.45)),
          ],
        ],
      ),
    );
  }

  Widget _pathRow(String label, String value, Color color) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      children: [
        Flexible(
          child: Text(label, style: type(12, color: subtle)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: type(12, color: color, weight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );

  List<Widget> _buildDeviceRoutes(
    TopologyData data,
    TopologyNode target,
    String targetId,
  ) {
    final wd = target.device;
    final entry = _deviceEntries[targetId];
    final live = liveEdgeView(
      target,
      sessionOnline: data.sessionOnline,
      directoryReady: data.directoryReady,
      busy: entry?.busy == true,
      result: entry?.result,
      notice: entry?.notice,
    );
    final result = entry?.result;
    var headline = live.shortLabel;
    var detail = live.detailLabel;
    String? footnote = entry?.checkedAt != null
        ? '检测于 ${formatClock(entry!.checkedAt!)} · 30 秒后失效'
        : null;
    if (result != null && result.outcome == DeviceProbeOutcome.reachable) {
      headline = '双向可达 · 约 ${formatDuration(result.elapsed)}';
      detail = result.peerReturnedProfile
          ? '已收到对方签名的加密回复，证明本机与「${target.name}」之间实时通道双向连通。'
          : '已收到对方签名的加密回复（对方未共享名称资料），证明实时通道双向连通。';
    } else if (result != null && result.outcome == DeviceProbeOutcome.timeout) {
      headline = '超时未确认（${formatDuration(result.elapsed)}）';
      detail = '等待窗口内未收到对方回复。可能是休眠、断网或实时转发拥塞；超时不代表对方关机或防火墙拦截。';
    }

    final transport = data.sessionOnline ? _transportStatus : null;
    final route = transport?.routes[target.account?.id];
    final mailReady = target.accountOnline && data.directoryReady
        ? transport?.irohReady?.contains(target.account?.id)
        : null;
    final channelText = switch (mailReady) {
      true => '消息通道就绪',
      false => '尚未连接',
      null => '未上报',
    };
    final last = target.account?.lastSeenAt ?? 0;
    final age = data.now - last;
    final heartbeat = last == 0
        ? target.statusLabel
        : age < -10
        ? '设备时间异常'
        : age < 60
        ? '${math.max(0, age)} 秒前'
        : age < 3600
        ? '${age ~/ 60} 分钟前'
        : '${age ~/ 3600} 小时前';
    if (transport?.connected == false &&
        !_irohReady(target) &&
        target.accountOnline &&
        result?.outcome == DeviceProbeOutcome.timeout) {
      detail = '本机 iroh 尚未就绪。请检查账号、设备公钥和网络状态。';
    }
    final roles = <Widget>[
      if (target.groupCoordinatorCount > 0)
        Label(
          target.groupCoordinatorCount > 1
              ? '${target.groupCoordinatorCount} 个群的调度设备'
              : '群调度设备',
          fg: accent,
          bg: surface,
        ),
    ];
    final blocker = deviceProbeBlocker(state, wd, at: data.now);
    final busy = entry?.busy == true;

    return [
      if (!_overview && roles.isNotEmpty) ...[
        Wrap(spacing: 6, runSpacing: 4, children: roles),
        const SizedBox(height: 8),
      ],
      _routeBox(
        title: '端到端探测',
        tone: live.tone,
        headline: headline,
        detail: detail,
        footnote: footnote,
        badgeKey: 'topology-live-result',
      ),
      _pathRow('设备心跳', heartbeat, target.accountOnline ? teal : subtle),
      _pathRow('iroh 通道', channelText, mailReady == true ? teal : subtle),
      _pathRow(
        '本机 iroh',
        transport?.label ?? '未上报',
        transport?.connected == true
            ? teal
            : transport?.connected == false
            ? amber
            : subtle,
      ),
      if (transport != null && transport.error.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(transport.error, style: type(12, color: amber)),
        ),
      _pathRow('近 30 秒回执', switch (route) {
        'iroh' => 'iroh 加密连接',
        _ => '未确认路径',
      }, route == null ? subtle : teal),
      if (target.accountOnline &&
          mailReady == false &&
          transport?.connected == true &&
          route == null)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            '本机已就绪，尚未收到对端回执。请测试连接以确认双向可达。',
            style: type(12, color: subtle),
          ),
        ),
      const SizedBox(height: 6),
      if (blocker != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(LucideIcons.info, size: 15, color: amber),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  blocker,
                  style: type(12, color: amber, height: 1.45),
                ),
              ),
            ],
          ),
        ),
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          key: const ValueKey('topology-run-check'),
          onPressed: blocker != null || busy || _checkingAll
              ? null
              : () => unawaited(_runDevice(targetId)),
          icon: busy
              ? const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(LucideIcons.activity, size: 17),
          label: Text(busy ? '正在检测…' : '检查可达性'),
        ),
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          if (wd != null)
            TextButton(
              key: const ValueKey('topology-open-host-status'),
              onPressed: () => showHostStatus(context, state, wd.account),
              child: const Text('运行详情'),
            ),
        ],
      ),
      const SizedBox(height: 4),
      Text(
        '实测通过只读名称请求完成端到端加密往返：不修改名称、无需对方授权、不启动模型。结果 30 秒后失效。',
        style: type(11, color: subtle, height: 1.5),
      ),
    ];
  }

  List<Widget> _buildCoordinatorRoutes(TopologyNode target) {
    final probeAvailable = _coordinatorProbe != null;
    final view = coordinatorEdgeView(
      targetNodeId: target.id,
      busy: _coordinatorBusy,
      enabled: probeAvailable,
      result: _coordinatorResult,
      notice: _coordinatorNotice,
    );
    final result = _coordinatorResult;

    String healthHeadline = view.shortLabel;
    String healthDetail = view.detailLabel;
    if (result != null) {
      final rtt = result.healthRttMs;
      if (result.reachable) {
        healthHeadline = '服务可达${rtt != null ? ' · $rtt ms' : ''}';
        healthDetail = '已收到 /health 200 响应，Coordinator Edge Function 进程在线。';
      } else if (result.httpResponded) {
        healthHeadline = '收到 HTTP ${result.healthHttpStatus}（服务异常）';
        healthDetail = '收到了 HTTP 响应，说明网络与 TLS 可达，但健康检查未返回 ok:true。';
      } else if (result.health == CoordinatorHealthStatus.timeout) {
        healthDetail = '在超时窗口内未收到 HTTP 响应；可能是网络慢、本机断网或服务不可达。';
      }
    }

    final (authTone, authHeadline, authDetail) = switch (result?.auth) {
      null || CoordinatorAuthStatus.notChecked => (
        TopologyEdgeTone.muted,
        '未检查鉴权链路',
        result != null
            ? '未取得当前账号的有效登录令牌，仅完成服务健康检查。'
            : '检查时会继续通过 net.whoami 验证登录态与上游 Auth 链路。',
      ),
      CoordinatorAuthStatus.verified => (
        TopologyEdgeTone.probeOk,
        '登录态与鉴权链路正常${result?.authRttMs != null ? ' · ${result!.authRttMs} ms' : ''}',
        'Coordinator、Supabase Auth 与设备会话状态校验全部通过。',
      ),
      CoordinatorAuthStatus.unauthorized => (
        TopologyEdgeTone.warning,
        '服务可达，登录令牌未通过验证',
        'Coordinator 已响应（401）。本机登录态可能已过期，请重新登录后再测鉴权链路。',
      ),
      CoordinatorAuthStatus.forbidden => (
        TopologyEdgeTone.warning,
        '服务可达，会话或账号权限被拒绝',
        'Coordinator 已响应（403${result?.authCode.isNotEmpty == true ? ' · ${result!.authCode}' : ''}）。会话可能已在账号侧注销，或登录方式需重新授权。',
      ),
      CoordinatorAuthStatus.dependencyUnavailable => (
        TopologyEdgeTone.warning,
        '服务可达，上游 Auth 校验暂不可用',
        'Coordinator 已响应（503${result?.authCode.isNotEmpty == true ? ' · ${result!.authCode}' : ''}），但它依赖的 Auth/会话服务暂时未确认。设备本身到 Coordinator 的 HTTPS 链路是通的。',
      ),
      CoordinatorAuthStatus.httpError => (
        TopologyEdgeTone.warning,
        '鉴权接口返回异常 HTTP 状态',
        '已收到 HTTP ${result?.authHttpStatus ?? ''} 响应，但未返回预期的 ok:true。',
      ),
      CoordinatorAuthStatus.timeout => (
        TopologyEdgeTone.warning,
        '鉴权链路检查超时',
        'Coordinator 健康检查已通过，但 net.whoami 在超时窗口内未完成。',
      ),
      CoordinatorAuthStatus.unreachable => (
        TopologyEdgeTone.warning,
        '鉴权链路连接中断',
        '健康检查通过后，net.whoami 未收到 HTTP 响应。',
      ),
    };

    final skew = result?.clockSkewSeconds;
    final clockNote = skew != null && skew.abs() >= 3
        ? '本机与 Coordinator 时钟偏差约 ${skew.abs()} 秒'
        : null;
    final canRun = probeAvailable && !_coordinatorBusy && !_checkingAll;

    return [
      Text('Coordinator（云端协调服务）', style: type(16, weight: FontWeight.w700)),
      const SizedBox(height: 4),
      Text(
        '群调度设备带有「调度」徽标，请选择对应设备节点检查。',
        style: type(11, color: subtle, height: 1.5),
      ),
      const SizedBox(height: 10),
      _routeBox(
        title: 'HTTPS 健康检查 · GET /health',
        tone: view.tone,
        headline: healthHeadline,
        detail: healthDetail,
        footnote: _coordinatorCheckedAt != null
            ? '检测于 ${formatClock(_coordinatorCheckedAt!)} · 30 秒后失效'
            : null,
        badgeKey: 'topology-coordinator-health',
      ),
      _routeBox(
        title: '鉴权与云端会话链路 · net.whoami',
        tone: authTone,
        headline: authHeadline,
        detail: authDetail,
        footnote: clockNote,
        badgeKey: 'topology-coordinator-auth',
      ),
      if (_coordinatorNotice != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(_coordinatorNotice!, style: type(12, color: amber)),
        ),
      if (!probeAvailable)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            '当前登录环境未提供 Coordinator 检查所需的会话存储。',
            style: type(12, color: amber),
          ),
        ),
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          key: const ValueKey('topology-run-check'),
          onPressed: canRun ? () => unawaited(_runCoordinator()) : null,
          icon: _coordinatorBusy
              ? const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(LucideIcons.cloud, size: 17),
          label: Text(_coordinatorBusy ? '正在检测…' : '检查可达性'),
        ),
      ),
      const SizedBox(height: 10),
      Text(
        '只发送轻量只读健康检查与 net.whoami（不发送任务、不读写消息队列、不探测公网 IP 用于连接）。超时只代表窗口内未收到响应。',
        style: type(11, color: subtle, height: 1.5),
      ),
    ];
  }

  Widget _buildLocalDetail(TopologyData data) {
    final view = state.session.view;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                data.local.name,
                style: type(16, weight: FontWeight.w700),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Label('本机', fg: forest, bg: tint),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          [
            if (data.local.platform.isNotEmpty) data.local.platform,
            if (data.localArchitecture.isNotEmpty) data.localArchitecture,
          ].join(' · '),
          style: type(12, color: subtle),
        ),
        const SizedBox(height: 12),
        _routeBox(
          title: '本机角色与连接',
          tone: state.session.online
              ? TopologyEdgeTone.linkOk
              : TopologyEdgeTone.muted,
          headline: data.local.statusLabel,
          detail: [
            data.localConnectionSummary,
            if (data.local.groupCoordinatorCount > 0)
              '本机是 ${data.local.groupCoordinatorCount} 个群的调度设备',
          ].join('\n'),
        ),
        if (view?.hasDevice() == true)
          Text(
            '本机 ID 与设备名称仅用于本地档案；远端寻址使用同账号设备 UUID 与证书指纹。',
            style: type(11, color: subtle, height: 1.5),
          ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            key: const ValueKey('topology-local-check-coordinator'),
            onPressed:
                _coordinatorProbe == null || _coordinatorBusy || _checkingAll
                ? null
                : () {
                    setState(() {
                      _viewingLocal = false;
                      _targetId = topologyCoordinatorId;
                    });
                    unawaited(_runCoordinator());
                  },
            icon: Icon(LucideIcons.cloud, size: 16),
            label: const Text('检查本机到 Coordinator'),
          ),
        ),
        const SizedBox(height: 6),
        OutlinedButton(
          onPressed: data.peers.isEmpty
              ? null
              : () => setState(() {
                  _viewingLocal = false;
                  _targetId = data.peers.first.id;
                }),
          child: const Text('选择目标设备'),
        ),
      ],
    );
  }
}

class _TopologyGraphCanvas extends StatefulWidget {
  const _TopologyGraphCanvas({
    required this.data,
    required this.specs,
    required this.iconForNode,
    required this.accentForNode,
    required this.onNodeTap,
    required this.peers,
    required this.measure,
    required this.localSelected,
  });
  final List<TopologyNode> peers;
  final _Resources Function(TopologyNode)? measure;
  final bool localSelected;

  final TopologyData data;
  final List<_EdgeSpec> specs;
  final IconData Function(TopologyNode) iconForNode;
  final Color Function(TopologyNode) accentForNode;
  final ValueChanged<TopologyNode> onNodeTap;

  @override
  State<_TopologyGraphCanvas> createState() => _TopologyGraphCanvasState();
}

class _TopologyGraphCanvasState extends State<_TopologyGraphCanvas> {
  final _transform = TransformationController();
  double _scale = 1, _dx = 0, _dy = 0;
  String? _fitSignature;
  Size? _viewportSize;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_syncTransform);
  }

  @override
  void dispose() {
    _transform.removeListener(_syncTransform);
    _transform.dispose();
    super.dispose();
  }

  void _syncTransform() {
    final m = _transform.value;
    _scale = m.getMaxScaleOnAxis();
    _dx = m.storage[12];
    _dy = m.storage[13];
  }

  void _applyTransform(double scale, double dx, double dy) {
    _transform.value = Matrix4.diagonal3Values(scale, scale, 1)
      ..setEntry(0, 3, dx)
      ..setEntry(1, 3, dy);
  }

  void _fit(Size childSize, Size viewport, {bool force = false}) {
    final signature =
        '${childSize.width.toStringAsFixed(1)}x${childSize.height.toStringAsFixed(1)}@${viewport.width.toStringAsFixed(1)}x${viewport.height.toStringAsFixed(1)}';
    if (!force && signature == _fitSignature) return;
    _fitSignature = signature;
    final scale = math
        .min(
          1.0,
          math.min(
            (viewport.width - 6) / childSize.width,
            (viewport.height - 6) / childSize.height,
          ),
        )
        .clamp(0.3, 1.0)
        .toDouble();
    final dx = (viewport.width - childSize.width * scale) / 2;
    final dy = (viewport.height - childSize.height * scale) / 2;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _applyTransform(scale, dx, dy);
    });
  }

  void _zoomBy(double factor, Size viewport) {
    final nextScale = (_scale * factor).clamp(0.3, 2.6).toDouble();
    final k = nextScale / (_scale == 0 ? 1 : _scale);
    final cx = viewport.width / 2;
    final cy = viewport.height / 2;
    final nx = cx - (cx - _dx) * k;
    final ny = cy - (cy - _dy) * k;
    _applyTransform(nextScale, nx, ny);
  }

  String _statusFor(TopologyNode node) {
    if (!node.isCoordinatorService) return node.statusLabel;
    for (final spec in widget.specs) {
      if (spec.toId == topologyCoordinatorId) return spec.view.shortLabel;
    }
    return node.statusLabel;
  }

  Widget _iconFor(TopologyNode node) => Icon(
    widget.iconForNode(node),
    size: 17,
    color: widget.accentForNode(node),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final vw = box.maxWidth.isFinite && box.maxWidth > 0
          ? box.maxWidth
          : 320.0;
      final vh = box.maxHeight.isFinite && box.maxHeight > 0
          ? box.maxHeight
          : 340.0;
      _viewportSize = Size(vw, vh);
      final textScale = MediaQuery.textScalerOf(context).scale(1);
      final layout = computeTopologyLayout(
        viewportWidth: vw,
        viewportHeight: vh,
        peerCount: widget.peers.length,
        textScale: textScale,
      );
      _fit(layout.size, Size(vw, vh));

      final centers = <String, Offset>{
        topologyLocalId: layout.localCenter,
        topologyCoordinatorId: layout.coordinatorCenter,
        for (var i = 0; i < widget.peers.length; i++)
          widget.peers[i].id: layout.peerCenters[i],
      };
      final palette = TopologyPalette.of(context);
      final paintEdges = <TopologyPaintEdge>[
        for (final spec in widget.specs)
          TopologyPaintEdge(
            view: spec.view,
            from: centers[spec.fromId]!,
            to: centers[spec.toId]!,
            bend: spec.bend,
            selected: spec.selected,
            dimmed: spec.dimmed,
          ),
      ];

      final pills = <Widget>[
        for (final spec in widget.specs)
          if (spec.showPill)
            Positioned(
              left: topologyCurvePoint(
                centers[spec.fromId]!,
                centers[spec.toId]!,
                spec.bend,
                0.5,
              ).dx,
              top: topologyCurvePoint(
                centers[spec.fromId]!,
                centers[spec.toId]!,
                spec.bend,
                0.5,
              ).dy,
              child: FractionalTranslation(
                translation: const Offset(-0.5, -0.5),
                child: _EdgePill(
                  key: ValueKey('topology-edge-pill-${spec.id}'),
                  label: spec.view.shortLabel,
                  color: palette.forTone(spec.view.tone),
                  background: Theme.of(context).colorScheme.surface,
                  selected: spec.selected,
                ),
              ),
            ),
      ];

      final nodes = <Widget>[
        for (final node in [
          widget.data.local,
          widget.data.coordinator,
          ...widget.peers,
        ])
          Positioned(
            left: centers[node.id]!.dx,
            top: centers[node.id]!.dy,
            child: FractionalTranslation(
              translation: const Offset(-0.5, -0.5),
              child: _NodeCard(
                key: ValueKey('topology-node-${node.id}'),
                node: node,
                width: layout.nodeWidth,
                height: layout.nodeHeight,
                resources: node.isCoordinatorService
                    ? null
                    : widget.measure?.call(node),
                selected: node.isLocal
                    ? widget.localSelected
                    : widget.specs.any((s) => s.selected && s.toId == node.id),
                icon: _iconFor(node),
                accent: widget.accentForNode(node),
                statusText: _statusFor(node),
                onTap: () => widget.onNodeTap(node),
              ),
            ),
          ),
      ];

      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: BoxDecoration(
            color: Theme.of(context).brightness == Brightness.light
                ? const Color(0xfff6f8f5)
                : surface,
            border: Border.all(color: line),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  key: const ValueKey('topology-interactive-viewer'),
                  transformationController: _transform,
                  constrained: false,
                  minScale: 0.3,
                  maxScale: 2.6,
                  boundaryMargin: const EdgeInsets.all(160),
                  clipBehavior: Clip.hardEdge,
                  child: RepaintBoundary(
                    child: SizedBox(
                      width: layout.size.width,
                      height: layout.size.height,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: TopologyEdgesPainter(
                                edges: paintEdges,
                                palette: palette,
                                nodeWidth: layout.nodeWidth,
                                nodeHeight: layout.nodeHeight,
                              ),
                            ),
                          ),
                          ...pills,
                          ...nodes,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 8,
                top: 8,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface.withAlpha(235),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: line),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _CanvasToolButton(
                        key: const ValueKey('topology-zoom-in'),
                        tooltip: '放大拓扑图',
                        icon: LucideIcons.plus,
                        onPressed: () =>
                            _zoomBy(1.25, _viewportSize ?? Size(vw, vh)),
                      ),
                      _CanvasToolButton(
                        tooltip: '缩小拓扑图',
                        icon: LucideIcons.minus,
                        onPressed: () =>
                            _zoomBy(0.8, _viewportSize ?? Size(vw, vh)),
                      ),
                      _CanvasToolButton(
                        tooltip: '适应画布',
                        icon: LucideIcons.maximize,
                        onPressed: () =>
                            _fit(layout.size, Size(vw, vh), force: true),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _CanvasToolButton extends StatelessWidget {
  const _CanvasToolButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    icon: Icon(icon, size: 16),
    constraints: const BoxConstraints.tightFor(width: 36, height: 36),
    padding: EdgeInsets.zero,
    style: IconButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
  );
}

class _EdgePill extends StatelessWidget {
  const _EdgePill({
    super.key,
    required this.label,
    required this.color,
    required this.background,
    required this.selected,
  });

  final String label;
  final Color color, background;
  final bool selected;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: color.withAlpha(selected ? 180 : 105),
            width: selected ? 1.2 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Dot(color, size: 5),
            const SizedBox(width: 4),
            Text(
              label,
              style: type(10, color: color, weight: FontWeight.w600),
              maxLines: 1,
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _resourceRow(_Resources value) => Row(
  children: [
    for (final item in [
      ('CPU', value.cpu),
      ('内存', value.memory),
      ('磁盘', value.disk),
    ])
      Expanded(
        child: Column(
          children: [
            Text(
              item.$1,
              style: type(10, color: subtle, height: 1.15),
              maxLines: 1,
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                item.$2,
                style: type(11, weight: FontWeight.w600, height: 1.25),
              ),
            ),
          ],
        ),
      ),
  ],
);

class _NodeCard extends StatelessWidget {
  const _NodeCard({
    super.key,
    required this.node,
    required this.width,
    required this.height,
    required this.selected,
    required this.icon,
    required this.accent,
    required this.statusText,
    required this.resources,
    required this.onTap,
  });

  final TopologyNode node;
  final double width, height;
  final bool selected;
  final Widget icon;
  final Color accent;
  final String statusText;
  final _Resources? resources;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final badges = <Widget>[
      if (node.isLocal)
        _TinyBadge('本机', fg: forest, bg: tint)
      else if (node.isCoordinatorService)
        _TinyBadge('云服务', fg: accent, bg: tint)
      else ...[
        if (node.groupCoordinatorCount > 0)
          _TinyBadge('调度', fg: accent, bg: tint),
      ],
    ];
    final semanticsLabel = [
      node.label,
      ...node.roleLabels,
      statusText,
    ].join('，');

    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel,
      child: Tooltip(
        message: '$semanticsLabel（点按查看或选择检测）',
        child: Material(
          color: selected ? tint : Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(14),
          elevation: selected ? 2 : 0,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              width: width,
              height: height,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: selected ? accent : line,
                  width: selected ? 1.8 : 1,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 27,
                        height: 27,
                        decoration: BoxDecoration(
                          color: surface,
                          shape: BoxShape.circle,
                        ),
                        child: icon,
                      ),
                      Positioned(
                        right: -3,
                        top: -2,
                        child: Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: accent,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Theme.of(context).colorScheme.surface,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    node.isCoordinatorService ? 'Coordinator' : node.label,
                    textAlign: TextAlign.center,
                    style: type(
                      12,
                      color: ink,
                      weight: FontWeight.w700,
                      height: 1.15,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    statusText,
                    textAlign: TextAlign.center,
                    style: type(
                      10.5,
                      color: accent == muted ? subtle : accent,
                      weight: FontWeight.w500,
                      height: 1.15,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (resources != null) ...[
                    const SizedBox(height: 5),
                    _resourceRow(resources!),
                  ],
                  if (badges.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 3,
                      runSpacing: 2,
                      children: badges,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TinyBadge extends StatelessWidget {
  const _TinyBadge(this.text, {required this.fg, required this.bg});
  final String text;
  final Color fg, bg;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      text,
      style: type(9, color: fg, weight: FontWeight.w600, height: 1.1),
      maxLines: 1,
    ),
  );
}
