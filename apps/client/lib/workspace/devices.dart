import 'package:onagents_client_sdk/onagents_client_sdk.dart';

/// The Harness decides whether a route is online. A cached observation can
/// expire before the next snapshot, e.g. while the client is suspended.
/// Match Roster::view in crates/mail, never make a disconnected peer online.
extension AccountPresence on AccountDevice {
  bool get _suspending => activity == DeviceActivity.ACTIVITY_SUSPENDING;

  int? get presenceExpiresAt => lastSeenAt == 0 || (!online && !_suspending)
      ? null
      : lastSeenAt + (_suspending ? 900 : 50) + 1;

  bool _current(int? at) {
    // Legacy snapshots do not carry timestamps. Keep the Host's decision.
    if (lastSeenAt == 0) return true;
    final now = at ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final until = presenceExpiresAt;
    return until != null && now >= lastSeenAt - 10 && now < until;
  }

  bool reachable([int? at]) => online && !_suspending && _current(at);
  bool sleeping([int? at]) => _suspending && _current(at);
}

/// A paired route and an account route can point to the same Host. Keep
/// their permissions and reachability separate even when sharing a row.
class WorkspaceDevice {
  WorkspaceDevice._({
    required this.peer,
    required this.account,
    required this.agents,
    required this.directOnline,
    required this.accountOnline,
    required this.syncPending,
    required this.sleepReported,
  });

  final LinkedHost? peer;
  final AccountDevice? account;
  final List<AccountAgent> agents;
  final bool directOnline, accountOnline, syncPending, sleepReported;

  String get id => peer?.hostId ?? account!.hostId;
  String get name => peer?.name ?? account!.name;
  String get platform => peer?.platform.isNotEmpty == true
      ? peer!.platform
      : account?.platform ?? '';
  bool get online => directOnline || accountOnline;
  bool get busy =>
      accountOnline && account?.activity == DeviceActivity.ACTIVITY_BUSY;

  String get status {
    if (busy) return '忙碌';
    if (online) return '在线';
    if (sleepReported) return '休眠';
    return syncPending ? '待同步' : '离线';
  }

  String get connections => [
    if (account != null)
      syncPending
          ? '同账号待同步'
          : sleepReported
          ? '系统已报告即将休眠'
          : accountOnline
          ? '同账号在线'
          : '同账号离线',
    if (peer != null) directOnline ? '直连在线' : '直连离线',
  ].join(' · ');

  String get details {
    final at = account?.lastSeenAt ?? 0;
    final parts = [if (platform.isNotEmpty) platform, connections];
    if (at > 0 && !accountOnline) {
      final seen = DateTime.fromMillisecondsSinceEpoch(at * 1000);
      String two(int n) => n.toString().padLeft(2, '0');
      parts.add(
        '上次在线 ${seen.year}-${two(seen.month)}-${two(seen.day)} ${two(seen.hour)}:${two(seen.minute)}',
      );
    }
    return parts.join(' · ');
  }

  static List<WorkspaceDevice> merge({
    required Iterable<LinkedHost> peers,
    required Iterable<AccountDevice> accounts,
    required bool connected,
    required bool directoryReady,
  }) {
    final paired = <String, LinkedHost>{};
    final devices = <String, AccountDevice>{};
    final profiles = <String, Map<String, AccountAgent>>{};
    for (final peer in peers) {
      if (peer.hostId.isNotEmpty) paired.putIfAbsent(peer.hostId, () => peer);
    }
    for (final device in accounts) {
      if (device.hostId.isEmpty) continue;
      devices.putIfAbsent(device.hostId, () => device);
      final agents = profiles.putIfAbsent(device.hostId, () => {});
      for (final agent in device.agents) {
        if (agent.id.isNotEmpty) agents.putIfAbsent(agent.id, () => agent);
      }
    }
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return [
      for (final id in {...paired.keys, ...devices.keys})
        WorkspaceDevice._(
          peer: paired[id],
          account: devices[id],
          agents: profiles[id]?.values.toList() ?? const [],
          directOnline: connected && paired[id]?.online == true,
          accountOnline:
              connected &&
              directoryReady &&
              devices[id]?.reachable(now) == true,
          syncPending: connected && devices.containsKey(id) && !directoryReady,
          sleepReported:
              connected && directoryReady && devices[id]?.sleeping(now) == true,
        ),
    ];
  }
}
