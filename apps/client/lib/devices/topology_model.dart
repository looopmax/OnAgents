import 'dart:math' as math;

import 'package:flutter/widgets.dart' show Offset, Size;
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';

import '../workspace/controller.dart';
import '../workspace/devices.dart';

const topologyLocalId = 'local';
const topologyCoordinatorId = 'coordinator';
const topologyDevicePrefix = 'device:';

String topologyDeviceNodeId(String hostId) => '$topologyDevicePrefix$hostId';

enum TopologyEdgeKind { live, direct, coordinator }

enum TopologyEdgeTone { probeOk, linkOk, heartbeatOk, warning, muted, busy }

enum TopologyLineStyle { solid, dashed, dotted, dashDot }

int topologyNow() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

class TopologyNode {
  TopologyNode._({
    required this.id,
    required this.name,
    required this.label,
    required this.platform,
    required this.statusLabel,
    required this.isLocal,
    required this.isCoordinatorService,
    required this.managerRole,
    required this.groupCoordinatorCount,
    required this.paired,
    required this.directOnline,
    required this.directUnsynced,
    required this.accountOnline,
    required this.sleepReported,
    required this.syncPending,
    required this.device,
  });

  final String id;
  final String name;
  final String label;
  final String platform;
  final String statusLabel;
  final bool isLocal;
  final bool isCoordinatorService;
  final bool managerRole;
  final int groupCoordinatorCount;
  final bool paired;
  final bool directOnline;
  final bool directUnsynced;
  final bool accountOnline;
  final bool sleepReported;
  final bool syncPending;
  final WorkspaceDevice? device;

  AccountDevice? get account => device?.account;

  List<String> get roleLabels => [
    if (isLocal) '本机',
    if (managerRole) '管理设备',
    if (groupCoordinatorCount > 0) '群调度',
  ];

  String get platformIconKey {
    final p = platform.toLowerCase();
    if (p.contains('android') ||
        p.contains('ios') ||
        p.contains('harmony') ||
        p.contains('ohos')) {
      return 'phone';
    }
    if (p.contains('windows') || p.contains('mac')) return 'laptop';
    return 'desktop';
  }
}

class TopologyData {
  factory TopologyData.fromState(WorkspaceController state, {int? at}) =>
      TopologyData._(
        hosts: state.session.view?.hosts ?? HostDirectory(),
        sessionOnline: state.session.online,
        directoryReady: state.directoryReady,
        directoryPaused: state.directoryPaused,
        hasDirectory: state.hasDirectory,
        now: at ?? topologyNow(),
        localDeviceId: state.localDeviceId,
        localName: state.device,
        localPlatform: state.session.view?.device.platform ?? '',
        localArchitecture: state.session.view?.device.architecture ?? '',
        localBusy:
            state.session.working || state.book.busyThread.startsWith('agent/'),
        merged: state.devices,
        groups: state.book.groups,
        labelFor: state.accountDeviceLabel,
      );

  TopologyData._({
    required this.hosts,
    required this.sessionOnline,
    required this.directoryReady,
    required this.directoryPaused,
    required this.hasDirectory,
    required this.now,
    required this.localDeviceId,
    required this.localArchitecture,
    required String localName,
    required String localPlatform,
    required bool localBusy,
    required List<WorkspaceDevice> merged,
    required List<ChatGroup> groups,
    required String Function(AccountDevice?) labelFor,
  }) {
    final member = hosts.role == HostRole.PARTICIPANT;
    final waiting =
        member &&
        !hosts.peers.any((p) => p.hostId == hosts.managerId && p.online);
    waitingManager = waiting;
    final sharedGroups = groups.where((g) => !g.archived).toList();
    final localGroupCount = localDeviceId.isEmpty
        ? 0
        : sharedGroups.where((g) => g.homeDeviceId == localDeviceId).length;

    local = TopologyNode._(
      id: topologyLocalId,
      name: localName,
      label: localName,
      platform: localPlatform,
      statusLabel: !sessionOnline
          ? '未连接'
          : localBusy
          ? '忙碌'
          : '在线',
      isLocal: true,
      isCoordinatorService: false,
      managerRole: hosts.role == HostRole.MANAGER,
      groupCoordinatorCount: localGroupCount,
      paired: hosts.role != HostRole.STANDALONE,
      directOnline:
          sessionOnline &&
          !hosts.paused &&
          (member || hosts.role == HostRole.MANAGER),
      directUnsynced: false,
      accountOnline: directoryReady,
      sleepReported: false,
      syncPending: false,
      device: null,
    );

    coordinator = TopologyNode._(
      id: topologyCoordinatorId,
      name: 'Coordinator',
      label: 'Coordinator（云端协调服务）',
      platform: 'HTTPS',
      statusLabel: '云服务',
      isLocal: false,
      isCoordinatorService: true,
      managerRole: false,
      groupCoordinatorCount: 0,
      paired: false,
      directOnline: false,
      directUnsynced: false,
      accountOnline: false,
      sleepReported: false,
      syncPending: false,
      device: null,
    );

    final nameCounts = <String, int>{};
    for (final d in merged) {
      nameCounts[d.name] = (nameCounts[d.name] ?? 0) + 1;
    }
    final nodes = <TopologyNode>[];
    for (final d in merged) {
      final account = d.account;
      final peer = d.peer;
      final isManagerPeer =
          hosts.managerId.isNotEmpty && d.id == hosts.managerId;
      final unsynced =
          sessionOnline &&
          !hosts.paused &&
          waiting &&
          !isManagerPeer &&
          peer != null;
      final directOnline =
          sessionOnline &&
          !hosts.paused &&
          (!waiting || isManagerPeer) &&
          peer?.online == true;
      final accountOnline =
          sessionOnline &&
          directoryReady &&
          account != null &&
          account.reachable(now);
      final sleepReported =
          sessionOnline &&
          directoryReady &&
          account != null &&
          account.sleeping(now);
      final syncPending = sessionOnline && account != null && !directoryReady;
      final busy =
          accountOnline && account.activity == DeviceActivity.ACTIVITY_BUSY;
      final statusLabel = busy
          ? '忙碌'
          : (directOnline || accountOnline)
          ? '在线'
          : sleepReported
          ? '休眠'
          : syncPending
          ? '待同步'
          : '离线';
      final shortName = d.name.isEmpty ? '未命名设备' : d.name;
      final label = account != null
          ? labelFor(account)
          : (nameCounts[d.name] ?? 0) > 1
          ? '$shortName · ${d.id.substring(0, math.min(6, d.id.length))}'
          : shortName;
      final groupCount = account == null
          ? 0
          : sharedGroups
                .where(
                  (g) =>
                      g.homeDeviceId.isNotEmpty && g.homeDeviceId == account.id,
                )
                .length;
      nodes.add(
        TopologyNode._(
          id: topologyDeviceNodeId(d.id),
          name: shortName,
          label: label,
          platform: d.platform,
          statusLabel: statusLabel,
          isLocal: false,
          isCoordinatorService: false,
          managerRole: isManagerPeer,
          groupCoordinatorCount: groupCount,
          paired: peer != null,
          directOnline: directOnline,
          directUnsynced: unsynced,
          accountOnline: accountOnline,
          sleepReported: sleepReported,
          syncPending: syncPending,
          device: d,
        ),
      );
    }
    nodes.sort((a, b) {
      final byName = a.name.compareTo(b.name);
      return byName != 0 ? byName : a.id.compareTo(b.id);
    });
    peers = List.unmodifiable(nodes);
  }

  final HostDirectory hosts;
  final bool sessionOnline, directoryReady, directoryPaused, hasDirectory;
  final int now;
  final String localDeviceId, localArchitecture;
  late final bool waitingManager;
  late final TopologyNode local, coordinator;
  late final List<TopologyNode> peers;

  List<TopologyNode> get nodes => [local, coordinator, ...peers];

  String get managerAddress => hosts.managerAddress;
  String get checkingAddress => hosts.checkingAddress;
  bool get directPaused => hosts.paused;
  bool get spaceActive =>
      hosts.role == HostRole.MANAGER || hosts.role == HostRole.PARTICIPANT;

  String get spaceSummary {
    if (!spaceActive || hosts.change.isEmpty) return '未加入直连空间';
    if (!sessionOnline) return '本机服务未连接';
    if (hosts.paused) return '直连已暂停';
    if (hosts.checkingAddress.isNotEmpty) return '正在核验直连地址';
    if (waitingManager) return '管理设备未连接';
    final count = peers.where((p) => p.paired && p.directOnline).length;
    return '直连在线 $count / ${peers.where((p) => p.paired).length}';
  }

  TopologyNode? nodeById(String id) {
    for (final node in nodes) {
      if (node.id == id) return node;
    }
    return null;
  }

  WorkspaceDevice? workspaceDeviceForNode(String id) {
    for (final p in peers) {
      if (p.id == id) return p.device;
    }
    return null;
  }

  String get localConnectionSummary {
    if (!sessionOnline) return '本机服务未连接';
    if (!hasDirectory) return '尚未读取同账号目录';
    if (directoryPaused) return '目录重连中';
    return directoryReady ? '同账号目录已同步' : '目录同步中';
  }
}

String? deviceProbeBlocker(
  WorkspaceController state,
  WorkspaceDevice? device, {
  int? at,
}) {
  if (device == null) return '目标设备已不在当前列表中';
  if (!state.session.online) return '本机服务未连接，无法发起实时探测';
  if (state.session.view?.capabilities.deviceNaming != true) {
    return '当前本机服务不支持设备实时探测';
  }
  final account = device.account;
  if (account == null) return '该设备尚未同步到同账号目录，当前只显示直连信息';
  if (state.localDeviceId.isEmpty) return '本机设备标识尚未同步，请稍后再试';
  if (account.id == state.localDeviceId) return '起点与目标是同一台设备';
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(account.hostId)) {
    return '该设备证书指纹无效，请刷新设备目录';
  }
  if (!state.directoryReady) return '设备目录正在重连，恢复后可发起实时探测';
  final now = at ?? topologyNow();
  final current = state.accountDevices
      .where((d) => d.id == account.id && d.hostId == account.hostId)
      .firstOrNull;
  if (current == null) return '目标设备已不在同账号目录中';
  if (!current.reachable(now)) {
    return current.sleeping(now)
        ? '对方系统报告即将休眠，现有接口暂不向其发起探测'
        : '对方心跳已过期（约 50 秒未上报），现有接口暂不向其发送探测';
  }
  return null;
}

class TopologyEdgeView {
  const TopologyEdgeView({
    required this.kind,
    required this.targetNodeId,
    required this.tone,
    required this.lineStyle,
    required this.shortLabel,
    required this.detailLabel,
  });

  final TopologyEdgeKind kind;
  final String targetNodeId;
  final TopologyEdgeTone tone;
  final TopologyLineStyle lineStyle;
  final String shortLabel;
  final String detailLabel;

  bool get hasProbeResult => tone == TopologyEdgeTone.probeOk;
}

TopologyEdgeView liveEdgeView(
  TopologyNode node, {
  required bool sessionOnline,
  required bool directoryReady,
  bool busy = false,
  DeviceProbeResult? result,
  String? notice,
}) {
  TopologyEdgeView build(
    TopologyEdgeTone tone,
    TopologyLineStyle style,
    String shortLabel,
    String detailLabel,
  ) => TopologyEdgeView(
    kind: TopologyEdgeKind.live,
    targetNodeId: node.id,
    tone: tone,
    lineStyle: style,
    shortLabel: shortLabel,
    detailLabel: detailLabel,
  );

  if (busy) {
    return build(
      TopologyEdgeTone.busy,
      TopologyLineStyle.dashed,
      '检测中',
      '正在通过实时加密通道等待对方回复',
    );
  }
  if (result != null) {
    if (result.outcome == DeviceProbeOutcome.reachable) {
      return build(
        TopologyEdgeTone.probeOk,
        TopologyLineStyle.solid,
        '可达',
        '实时加密通道双向可达（刚刚实测）',
      );
    }
    if (result.outcome == DeviceProbeOutcome.timeout) {
      return build(
        TopologyEdgeTone.warning,
        TopologyLineStyle.dashed,
        '超时',
        '等待对方回复超时（未确认可达）',
      );
    }
  }
  if (notice != null && notice.isNotEmpty) {
    return build(
      TopologyEdgeTone.muted,
      TopologyLineStyle.dotted,
      '未发起',
      notice,
    );
  }
  if (!sessionOnline) {
    return build(
      TopologyEdgeTone.muted,
      TopologyLineStyle.dotted,
      '未连接',
      '本机服务未连接',
    );
  }
  if (node.account == null) {
    return build(
      TopologyEdgeTone.muted,
      TopologyLineStyle.dotted,
      '无路由',
      '未同步到同账号目录，无实时加密通道路由',
    );
  }
  if (!directoryReady || node.syncPending) {
    return build(
      TopologyEdgeTone.warning,
      TopologyLineStyle.dashed,
      '待同步',
      '设备目录重连中，显示缓存心跳而非当前实测',
    );
  }
  if (node.sleepReported) {
    return build(
      TopologyEdgeTone.warning,
      TopologyLineStyle.dashed,
      '休眠',
      '对方系统报告即将休眠（来自心跳，未实测）',
    );
  }
  if (node.accountOnline) {
    return build(
      TopologyEdgeTone.heartbeatOk,
      TopologyLineStyle.dashed,
      '心跳在线',
      '同账号心跳在线（50 秒内有上报，尚未实测实时通道）',
    );
  }
  return build(
    TopologyEdgeTone.muted,
    TopologyLineStyle.dotted,
    '离线',
    '同账号心跳离线或已过期（未实测）',
  );
}

TopologyEdgeView directEdgeView(
  TopologyNode node, {
  required bool sessionOnline,
  required bool paused,
}) {
  TopologyEdgeView build(
    TopologyEdgeTone tone,
    TopologyLineStyle style,
    String shortLabel,
    String detailLabel,
  ) => TopologyEdgeView(
    kind: TopologyEdgeKind.direct,
    targetNodeId: node.id,
    tone: tone,
    lineStyle: style,
    shortLabel: shortLabel,
    detailLabel: detailLabel,
  );
  if (!sessionOnline) {
    return build(
      TopologyEdgeTone.muted,
      TopologyLineStyle.dotted,
      '未连接',
      '本机服务未连接',
    );
  }
  if (paused) {
    return build(
      TopologyEdgeTone.warning,
      TopologyLineStyle.dotted,
      '已暂停',
      '直连链路已暂停',
    );
  }
  if (node.directUnsynced) {
    return build(
      TopologyEdgeTone.muted,
      TopologyLineStyle.dotted,
      '未同步',
      '管理设备未连接，其他成员的直连状态未同步到本机',
    );
  }
  if (node.directOnline) {
    return build(
      TopologyEdgeTone.linkOk,
      TopologyLineStyle.solid,
      '直连在线',
      'QUIC mTLS 直连心跳在线（来自被动心跳，非本次 ping）',
    );
  }
  return build(
    TopologyEdgeTone.muted,
    TopologyLineStyle.dotted,
    '直连离线',
    '最近直连心跳未在线',
  );
}

TopologyEdgeView coordinatorEdgeView({
  required String targetNodeId,
  bool busy = false,
  bool enabled = true,
  CoordinatorProbeResult? result,
  String? notice,
}) {
  TopologyEdgeView build(
    TopologyEdgeTone tone,
    TopologyLineStyle style,
    String shortLabel,
    String detailLabel,
  ) => TopologyEdgeView(
    kind: TopologyEdgeKind.coordinator,
    targetNodeId: targetNodeId,
    tone: tone,
    lineStyle: style,
    shortLabel: shortLabel,
    detailLabel: detailLabel,
  );
  if (busy) {
    return build(
      TopologyEdgeTone.busy,
      TopologyLineStyle.dashed,
      '检测中',
      '正在请求 Coordinator 健康检查与鉴权链路',
    );
  }
  if (result != null) {
    if (result.reachable) {
      return build(
        TopologyEdgeTone.probeOk,
        TopologyLineStyle.solid,
        '可达',
        'Coordinator HTTPS 服务可达（刚刚实测）',
      );
    }
    if (result.httpResponded) {
      return build(
        TopologyEdgeTone.warning,
        TopologyLineStyle.dashed,
        '异常',
        '收到 Coordinator HTTP 响应，但健康检查未通过',
      );
    }
    if (result.health == CoordinatorHealthStatus.timeout) {
      return build(
        TopologyEdgeTone.warning,
        TopologyLineStyle.dashed,
        '超时',
        'Coordinator 请求超时，未收到 HTTP 响应',
      );
    }
    return build(
      TopologyEdgeTone.warning,
      TopologyLineStyle.dotted,
      '未连通',
      '未收到 Coordinator HTTP 响应（本机断网或服务不可达均有可能）',
    );
  }
  if (notice != null && notice.isNotEmpty) {
    return build(
      TopologyEdgeTone.muted,
      TopologyLineStyle.dotted,
      '未发起',
      notice,
    );
  }
  if (!enabled) {
    return build(
      TopologyEdgeTone.muted,
      TopologyLineStyle.dotted,
      '不可用',
      '当前环境未提供 Coordinator 检查',
    );
  }
  return build(
    TopologyEdgeTone.muted,
    TopologyLineStyle.dashDot,
    '待检测',
    '尚未实测；点击检查验证 Coordinator 的 HTTPS 与鉴权链路',
  );
}

class TopologyLayout {
  const TopologyLayout({
    required this.size,
    required this.localCenter,
    required this.coordinatorCenter,
    required this.peerCenters,
    required this.nodeWidth,
    required this.nodeHeight,
  });

  final Size size;
  final Offset localCenter, coordinatorCenter;
  final List<Offset> peerCenters;
  final double nodeWidth, nodeHeight;
}

Offset topologyCurvePoint(
  Offset from,
  Offset to,
  double controlOffset,
  double t,
) {
  final chord = to - from;
  final length = chord.distance;
  final normal = length == 0
      ? Offset.zero
      : Offset(-chord.dy / length, chord.dx / length);
  final middle = Offset((from.dx + to.dx) / 2, (from.dy + to.dy) / 2);
  final control = middle + normal * controlOffset;
  final u = 1 - t;
  return from * (u * u) + control * (2 * u * t) + to * (t * t);
}

Offset topologyCurveTangent(
  Offset from,
  Offset to,
  double controlOffset,
  double t,
) {
  final chord = to - from;
  final length = chord.distance;
  final normal = length == 0
      ? Offset.zero
      : Offset(-chord.dy / length, chord.dx / length);
  final middle = Offset((from.dx + to.dx) / 2, (from.dy + to.dy) / 2);
  final control = middle + normal * controlOffset;
  return (control - from) * (2 * (1 - t)) + (to - control) * (2 * t);
}

bool _segmentHitsRect(
  Offset a,
  Offset b,
  Offset center,
  double halfW,
  double halfH,
) {
  var t0 = 0.0;
  var t1 = 1.0;
  final dx = b.dx - a.dx;
  final dy = b.dy - a.dy;

  bool clip(double p, double q) {
    if (p == 0) return q >= 0;
    final r = q / p;
    if (p < 0) {
      if (r > t1) return false;
      if (r > t0) t0 = r;
    } else {
      if (r < t0) return false;
      if (r < t1) t1 = r;
    }
    return true;
  }

  final left = center.dx - halfW;
  final right = center.dx + halfW;
  final top = center.dy - halfH;
  final bottom = center.dy + halfH;
  return clip(-dx, a.dx - left) &&
      clip(dx, right - a.dx) &&
      clip(-dy, a.dy - top) &&
      clip(dy, bottom - a.dy) &&
      t0 <= t1;
}

bool _spokesClearCenters(
  Offset localCenter,
  Offset coordinatorCenter,
  List<Offset> peerCenters,
  double nodeW,
  double nodeH,
  double margin,
) {
  for (var i = 0; i < peerCenters.length; i++) {
    final start = localCenter;
    final end = peerCenters[i];
    final targets = <Offset>[coordinatorCenter];
    for (var j = 0; j < peerCenters.length; j++) {
      if (j != i) targets.add(peerCenters[j]);
    }
    for (final target in targets) {
      if (_segmentHitsRect(
        start,
        end,
        target,
        nodeW / 2 + margin,
        nodeH / 2 + margin,
      )) {
        return false;
      }
    }
  }
  return true;
}

/// Whether no spoke crosses another node box or the local-to-Coordinator path.
bool topologyLayoutSpokesClear(TopologyLayout layout) {
  final peers = layout.peerCenters;
  if (!_spokesClearCenters(
    layout.localCenter,
    layout.coordinatorCenter,
    peers,
    layout.nodeWidth,
    layout.nodeHeight,
    4,
  )) {
    return false;
  }
  for (var i = 0; i < peers.length; i++) {
    if (_segmentHitsRect(
      layout.localCenter,
      layout.coordinatorCenter,
      peers[i],
      layout.nodeWidth / 2 + 4,
      layout.nodeHeight / 2 + 4,
    )) {
      return false;
    }
  }
  return true;
}

TopologyLayout computeTopologyLayout({
  required double viewportWidth,
  double viewportHeight = 420,
  required int peerCount,
  double textScale = 1.0,
}) {
  final compact = viewportWidth < 560;
  final scale = textScale.clamp(1.0, 2.2).toDouble();
  final nodeW = (compact ? 112.0 : 132.0) * (1 + (scale - 1) * 0.55);
  final nodeH = (compact ? 50.0 : 54.0) + 56 * scale;
  final pad = 24.0;
  const deltaDeg = 34.0;
  final alpha = (90 - deltaDeg) * math.pi / 180;
  // Exact clearance between Coordinator's box and the extreme spokes.
  final rc = nodeH / 2 + (nodeW / 2 + 22) * math.tan(alpha);

  final angles = <double>[
    for (var i = 0; i < peerCount; i++)
      if (peerCount == 1)
        0.0
      else if (peerCount == 2)
        (i == 0 ? 0.0 : 180.0) * math.pi / 180
      else
        ((-90 + deltaDeg + (360 - 2 * deltaDeg) * (i + 0.5) / peerCount) *
            math.pi /
            180),
  ];

  final preferredRx = math.max(compact ? 180.0 : 250.0, viewportWidth * 0.34);
  final preferredRy = math.max(compact ? 125.0 : 135.0, viewportHeight * 0.27);

  var rawPeers = <Offset>[];
  var found = peerCount == 0;
  for (var attempt = 0; attempt < 240 && !found; attempt++) {
    final k = 1.0 + attempt * 0.06;
    final rx = preferredRx * k;
    final ry = preferredRy * k;
    rawPeers = [
      for (final angle in angles)
        Offset(rx * math.cos(angle), ry * math.sin(angle)),
    ];
    final coordCenter = Offset(0, -rc);
    final all = [Offset.zero, coordCenter, ...rawPeers];
    var ok = true;
    const margin = 14.0;
    for (var i = 0; i < all.length && ok; i++) {
      for (var j = i + 1; j < all.length; j++) {
        final dx = (all[i].dx - all[j].dx).abs();
        final dy = (all[i].dy - all[j].dy).abs();
        if (dx < nodeW + margin && dy < nodeH + margin) {
          ok = false;
          break;
        }
      }
    }
    if (!ok) continue;
    if (!_spokesClearCenters(
      Offset.zero,
      coordCenter,
      rawPeers,
      nodeW,
      nodeH,
      10,
    )) {
      ok = false;
    }
    if (ok) {
      for (final p in rawPeers) {
        if (_segmentHitsRect(
          Offset.zero,
          coordCenter,
          p,
          nodeW / 2 + 10,
          nodeH / 2 + 10,
        )) {
          ok = false;
          break;
        }
      }
    }
    found = ok;
  }

  final coordRaw = Offset(0, -rc);
  final allRaw = [Offset.zero, coordRaw, ...rawPeers];
  var minX = double.infinity, minY = double.infinity;
  var maxX = -double.infinity, maxY = -double.infinity;
  for (final c in allRaw) {
    minX = math.min(minX, c.dx - nodeW / 2);
    maxX = math.max(maxX, c.dx + nodeW / 2);
    minY = math.min(minY, c.dy - nodeH / 2);
    maxY = math.max(maxY, c.dy + nodeH / 2);
  }
  final contentW = maxX - minX;
  final contentH = maxY - minY;
  final width = math.max(viewportWidth, contentW + pad * 2);
  final minHeight = compact ? 290.0 : 330.0;
  final height = math.max(
    math.max(minHeight, viewportHeight),
    contentH + pad * 2,
  );
  final shift = Offset(
    (width - contentW) / 2 - minX,
    (height - contentH) / 2 - minY,
  );

  return TopologyLayout(
    size: Size(width, height),
    localCenter: Offset.zero + shift,
    coordinatorCenter: coordRaw + shift,
    peerCenters: [for (final p in rawPeers) p + shift],
    nodeWidth: nodeW,
    nodeHeight: nodeH,
  );
}
