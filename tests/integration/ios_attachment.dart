// Desktop operations for the iOS attachment scenario. Only the isolated Host
// sees local file paths and approvals. Send the phone a directory, then a
// requested read-only preview, and retire access while it is still on screen.
import 'dart:io';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'account_smoke.dart' show until;
import 'smoke_support.dart';

Future<void> exercisePhonePreview(
  ConversationClient a,
  String device,
  String stage,
) async {
  final view = await a.read('');
  final phone = view.accountDirectory.devices.singleWhere(
    (d) => d.id == device && d.online && d.agents.isEmpty,
  );
  final agent = view.agents.singleWhere((v) => v.id == 'writer');
  final source = ScopedToolClient.forAgent(
    a.transport,
    owner: a.owner,
    agentId: agent.id,
    revision: agent.revision,
  );
  final sender = DeviceAttachments(a.transport, a.owner, phone);
  final existing = (await sender.outbox()).cards;
  if (stage == 'attachment-text' || stage == 'attachment-image') {
    final card = existing.single;
    if (stage == 'attachment-text') {
      await sender.withdraw(card);
    } else {
      final item = (await source.list()).items.singleWhere(
        (item) =>
            item.target == card.name && item.phase == AccessPhase.ACCESS_READY,
      );
      await source.revoke(item.id);
    }
    check(
      (await sender.outbox()).cards.isEmpty,
      'withdrawn item remains listed',
    );
    log('PASS  $stage retired by the Mac while still visible on the phone');
    return;
  }

  final image = stage == 'attachment-text-cleared';
  check(image || stage == 'attachments-empty', 'unexpected attachment request');
  check(existing.isEmpty, 'non-empty initial outbox');
  final root = (await source.list()).workspace;
  final name = image ? 'OnAgents.png' : '设备自检.txt';
  final target = File('$root/$name');
  if (image) {
    final icon = File(
      '../../apps/client/ios/Runner/Assets.xcassets/'
      'AppIcon.appiconset/Icon-App-60x60@3x.png',
    );
    await icon.copy(target.path);
  } else {
    await target.writeAsString(
      '书房 Mac · 设备自检\n'
      '服务已连接，当前只读。\n'
      '<script>throw Error()</script>',
    );
  }
  final draft = await source.prepare(
    kind: AccessKind.ACCESS_READ,
    directory: '',
    target: name,
    seconds: 300,
  );
  await source.allow(draft.receipt);
  await until<bool>('local preview', () async {
    final item = (await source.list(
      draft.receipt,
    )).items.firstWhere((item) => item.id == draft.receipt);
    if (item.phase == AccessPhase.ACCESS_RUNNING) return null;
    check(item.phase == AccessPhase.ACCESS_READY, 'failed to approve preview');
    return true;
  });
  final index = await sender.offer(source, draft.receipt);
  check(
    index.cards.single.name == name &&
        index.content.isEmpty &&
        !index.toString().contains(root),
    'unexpected preview contents',
  );
  log('PASS  isolated Mac approved $name for only the phone');
}
