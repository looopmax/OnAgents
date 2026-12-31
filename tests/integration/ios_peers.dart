// Desktop side of tool/check_ios_peers.py. Only isolated fixture sockets arrive
// on stdin. Device IDs and account details stay out of logs and screenshots.
import 'dart:convert';
import 'dart:io';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

import 'account_smoke.dart' show save, until;
import 'device_naming_smoke.dart' show exchange;
import 'inspection_smoke.dart' show checkAcp;
import 'ios_attachment.dart';
import 'smoke_support.dart';

Future<void> main(List<String> args) async {
  final config = jsonDecode(await stdin.transform(utf8.decoder).join()) as Map;
  ConversationClient desktop(String name) => ConversationClient(
    NativeTransport('', config['sockets'][name]),
    config['owners'][name],
  );
  final a = desktop('A'), b = desktop('B');
  if (args.single == 'seed') {
    for (final (client, machine, agent, icon) in [
      (a, '书房 Mac', '主编', 2),
      (b, '工作室 Mac', '审阅', 4),
    ]) {
      final reply = await client.transport.request(command(Operation.SYNC));
      final profile = reply.snapshot.device;
      final updated = await client.transport.request(
        command(
          Operation.RENAME_DEVICE,
          revision: profile.revision,
          text: machine,
        )..deviceId = profile.id,
      );
      check(
        updated.error.isEmpty && updated.snapshot.device.name == machine,
        'Failed to name desktop',
      );
      await save(client, agent, avatar: icon);
    }
    log(
      'PASS  two macOS Hosts published different Agents with identical local IDs',
    );
    return;
  }

  final device = config['phone'] as String;
  if (args.single.startsWith('attachment')) {
    await exercisePhonePreview(a, device, args.single);
    return;
  }
  if (args.single == 'models-denied' || args.single == 'models-resources') {
    final roster = (await a.read('')).accountDirectory;
    final phone = roster.devices.singleWhere(
      (d) => d.id == device && d.online && d.agents.isEmpty,
    );
    final local = DeviceModels(a.transport, a.owner, phone);
    final grant = args.single == 'models-denied';
    final permission = await local.perform(ModelAction.MODEL_ACCESS);
    if (grant) {
      check(permission.seconds == 0, 'Harness access leaked into model scope');
      await local.perform(
        ModelAction.MODEL_ALLOW,
        scope: ModelAction.MODEL_READ,
        confirmed: true,
      );
    } else {
      check(
        permission.scope == ModelAction.MODEL_READ &&
            permission.usageReady &&
            permission.recentCalls > 0,
        'missing local counters or read-only grant',
      );
      check(
        config['calls'] == permission.recentCalls &&
            config['input'] == permission.inputTokens.toInt() &&
            config['output'] == permission.outputTokens.toInt() &&
            config['missing'] == permission.missingUsage,
        'controller and Host totals disagree',
      );
      await local.perform(ModelAction.MODEL_REVOKE);
    }
    final current = await local.perform(ModelAction.MODEL_ACCESS);
    check(
      grant
          ? current.scope == ModelAction.MODEL_READ && current.seconds > 0
          : current.seconds == 0,
      'model grant state mismatch',
    );
    log(
      grant
          ? 'PASS  separate model read permission granted to this phone only'
          : 'PASS  device totals match account ledger on Mac A; permission revoked',
    );
    return;
  }
  if (args.single == 'manager-denied' || args.single == 'manager-created') {
    final view = await a.read('');
    final phone = view.accountDirectory.devices.singleWhere(
      (d) => d.id == device && d.online && d.agents.isEmpty,
    );
    final manager = HarnessManager(a.transport, a.owner, peer: phone);
    final allow = args.single == 'manager-denied';
    if (!allow) {
      final agent = view.agents.singleWhere((a) => a.member.name == '校对助手');
      check(
        view.agents.length == 2 &&
            agent.id != 'writer' &&
            agent.harnessId.isEmpty &&
            agent.allowRemoteSettings,
        'wrong remote edit',
      );
      check((await b.read('')).agents.length == 1, 'changed the wrong Mac');
    }
    final result = await manager.perform(
      allow ? HarnessAction.HARNESS_GRANT : HarnessAction.HARNESS_REVOKE,
    );
    check(
      result.state == HarnessState.HARNESS_READY &&
          (result.seconds > 0) == allow,
      'invalid administration grant',
    );
    log(
      allow
          ? 'PASS  iOS read-only inspection conferred no management authority; issued explicit grant'
          : 'PASS  iOS created and renamed a second agent on Mac A, B unchanged; management revoked',
    );
    return;
  }
  if (args.single == 'away' || args.single == 'back') {
    final online = args.single == 'back';
    for (final client in [a, b]) {
      await until<bool>(
        online ? 'phone back online' : 'phone offline',
        () async {
          final root = await client.read('');
          final visible = root.accountDirectory.devices.any(
            (d) => d.id == device && d.online == online && d.agents.isEmpty,
          );
          return visible ? true : null;
        },
        seconds: 85,
      );
    }
    log(
      online
          ? 'PASS  both desktops see controller online'
          : 'PASS  both desktops see controller offline',
    );
    return;
  }
  final thread = config['thread'] as String;
  Future<ConversationView> replica(ConversationClient client, int count) =>
      until<ConversationView>(
        'macOS copy of iOS group ($count rows)',
        () async {
          final root = await client.read('');
          if (!root.accountDirectory.devices.any(
            (d) => d.id == device && d.online && d.agents.isEmpty,
          )) {
            return null;
          }
          if (!root.groups.any(
            (g) => 'group/${g.id}' == thread && g.homeDeviceId == device,
          )) {
            return null;
          }
          final view = await client.read(thread, visibleThrough: 0);
          if (view.pending != 0 ||
              view.messages.length < count ||
              view.goal.state != GoalState.GOAL_SUCCEEDED ||
              view.messages.any((m) => m.state != ChatState.POSTED)) {
            return null;
          }
          check(view.messages.length == count, 'duplicate group message');
          return view;
        },
        seconds: 60,
      );

  if (args.single == 'revise') {
    final first = await replica(a, 6);
    final second = await replica(b, 6);
    check(
      first.goal.steps.length == 3 &&
          first.goal.id == second.goal.id &&
          first.goal.editions.single.body == second.goal.editions.single.body &&
          first.messages.last.text == first.goal.editions.single.body,
      'macOS copies of the three-step goal differ',
    );
    final revision = ConversationCommand(
      action: ConversationAction.REVISE_GOAL,
      thread: thread,
      goalId: second.goal.id,
      goalVersion: 1,
      text: '附上具体地点。',
    );
    final id = b.newId();
    await b.request(revision, id: id);
    await b.request(revision, id: id);
    log(
      'PASS  iOS is a controller on both Macs, three-step goal replicated, duplicate revision submitted',
    );
    return;
  }
  if (args.single == 'renamed') {
    const desktopName = '书房工作台';
    const phoneName = '随身控制端';
    final local = await a.transport.request(command(Operation.SYNC));
    check(
      local.error.isEmpty &&
          local.hasSnapshot() &&
          local.snapshot.device.name == desktopName,
      'iOS rename missing on A',
    );
    final homeId = (await a.read('')).accountDirectory.localDeviceId;
    check(homeId.isNotEmpty && homeId != device, 'missing desktop route');
    Future<AccountDevice> visible(String target, {String? name}) =>
        until<AccountDevice>('updated device heartbeat on B', () async {
          final dir = (await b.read('')).accountDirectory;
          if (!dir.ready || dir.syncPaused) return null;
          final matches = dir.devices.where((d) => d.id == target && d.online);
          if (matches.length != 1) return null;
          final peer = matches.single;
          return name == null || peer.name == name ? peer : null;
        }, seconds: 60);

    final mac = await visible(homeId, name: desktopName);
    final phone = await visible(device);
    check(
      phone.agents.isEmpty && phone.hostId != mac.hostId,
      'controller and desktop aliases collided',
    );
    final naming = DeviceNaming(b.transport, b.owner);
    final read = await exchange(naming, phone);
    check(
      read.state == DeviceNameState.NAME_READY &&
          read.name == phone.name &&
          read.revision > 0 &&
          !read.name.startsWith('移动设备 ') &&
          read.name != phoneName,
      'iOS did not publish its initial system profile',
    );
    final saved = await exchange(
      naming,
      phone,
      name: phoneName,
      revision: read.revision,
    );
    check(
      saved.state == DeviceNameState.NAME_READY &&
          saved.name == phoneName &&
          saved.revision == read.revision + 1,
      'iOS did not acknowledge the new label exactly once',
    );
    final updated = await visible(device, name: phoneName);
    check(
      updated.id == phone.id &&
          updated.hostId == phone.hostId &&
          updated.agents.isEmpty &&
          (await visible(homeId, name: desktopName)).hostId == mac.hostId,
      'rename changed controller or desktop identity',
    );
    log('PASS  iOS renamed A, B renamed iOS, both directory identities stable');
    return;
  }
  check(args.single == 'verify', 'unknown desktop phase');
  for (final (client, label) in [(a, '书房 Mac'), (b, '工作室 Mac')]) {
    final view = await replica(client, 9);
    check(
      view.goal.accepted &&
          view.goal.editions.length == 2 &&
          view.goal.editions.last.request == '附上具体地点。' &&
          view.messages.last.text == '已验收第 2 版成果',
      'accepted revision missing from a desktop',
    );
    final local = await client.transport.request(command(Operation.SYNC));
    check(
      local.error.isEmpty &&
          local.hasSnapshot() &&
          local.snapshot.device.name == label,
      '$label: local Harness snapshot unavailable or device name changed',
    );
    checkAcp(local.snapshot.acp, label);
    final phone = (await client.read('')).accountDirectory.devices.singleWhere(
      (d) => d.id == device && d.online && d.agents.isEmpty,
      orElse: () => throw StateError('$label: iOS no longer online'),
    );
    final inspector = HostInspector(client.transport, client.owner);
    try {
      final grant = await inspector.perform(
        phone,
        InspectionAction.SHARE_HOST_STATUS,
      );
      check(
        grant.shareSeconds > 0 && grant.shareSeconds <= 300,
        '$label: missing temporary iOS status grant',
      );
    } on InspectionFailure {
      throw StateError('$label: Harness rejected iOS status sharing');
    }
  }
  final other = await desktop('C').read('');
  check(
    other.groups.isEmpty &&
        other.accountDirectory.devices.every((d) => d.id != device),
    'account isolation failed',
  );
  log(
    'PASS  both Macs confirm one acceptance of revision 2, ACP v1/v2 status granted to iOS, unrelated account isolated',
  );
}
