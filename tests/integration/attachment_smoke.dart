// dart run account_smoke.dart --attachments <macOS Host>
// Three independent processes on real IPC and the signed account transport.
part of 'account_smoke.dart';

Future<void> exerciseAttachments(
  ConversationClient a,
  ConversationClient b,
  ConversationClient c,
  Future<dynamic> Function(Map<String, dynamic>) control,
) async {
  final writer = await save(a, '资料方');
  await save(b, '查看方');
  await Future.wait([findAgent(a, '查看方'), findAgent(b, '资料方')]);
  final peerB = (await roster(a)).devices.single;
  final peerA = (await roster(b)).devices.single;
  final source = ScopedToolClient.forAgent(
    a.transport,
    owner: a.owner,
    agentId: writer.id,
    revision: writer.revision,
  );
  final sender = DeviceAttachments(a.transport, a.owner, peerB);
  final receiver = DeviceAttachments(b.transport, b.owner, peerA);
  Future<void> blocked(String label, Future<dynamic> Function() fn) async {
    try {
      await fn();
    } on AttachmentFailure {
      return;
    } on FormatException {
      return;
    }
    throw StateError('accepted $label');
  }

  const marker = 'reviewed-file-marker-42857';
  final root = (await source.list()).workspace;
  final privateFile = File(
    await control({
          'action': 'create-review-file',
          'contents': '$marker\nline two',
        })
        as String,
  );
  final note = await source.prepare(
    kind: AccessKind.ACCESS_READ,
    directory: privateFile.parent.path,
    target: privateFile.uri.pathSegments.last,
    seconds: 300,
  );
  await blocked('unapproved receipt', () => sender.offer(source, note.receipt));
  check(
    (await receiver.list()).cards.isEmpty,
    'empty directory revealed unapproved preview',
  );
  await source.allow(note.receipt);
  Future<bool> ready(
    String token,
  ) => until('locally approved result', () async {
    final r = (await source.list(token)).items.firstWhere((e) => e.id == token);
    if (r.phase == AccessPhase.ACCESS_RUNNING) return null;
    check(r.phase == AccessPhase.ACCESS_READY, 'local result not available');
    return true;
  });
  await ready(note.receipt);
  final offered = await sender.offer(source, note.receipt);
  check(
    offered.cards.length == 1 && offered.content.isEmpty,
    'offer leaked plaintext',
  );
  await blocked('duplicate offer', () => sender.offer(source, note.receipt));
  final wrong = (peerA.deepCopy()..hostId = '0' * 64);
  await blocked(
    'wrong cert',
    () => DeviceAttachments(b.transport, b.owner, wrong).list(),
  );
  await blocked(
    'other account',
    () => DeviceAttachments(c.transport, c.owner, peerA).list(),
  );
  final index = await receiver.list();
  check(
    index.cards.length == 1 &&
        index.content.isEmpty &&
        !index.toString().contains(marker) &&
        !index.toString().contains(privateFile.parent.path),
    'index carried body or path',
  );
  final card = index.cards.single;
  await blocked(
    'wrong revision',
    () => receiver.open(card.deepCopy()..revision += 1),
  );
  final preview = await receiver.open(card);
  check(
    utf8.decode(preview.content) == '$marker\nline two' &&
        preview.leaseSeconds > 0 &&
        preview.leaseSeconds <= 12,
    'wrong payload or duration',
  );
  log(
    'PASS  two-step approval, same-account and pin binding, inert text preview, short display lease',
  );
  await control({'action': 'resume_partition', 'enabled': true});
  var active = true;
  final cancelled = blocked(
    'cancelled request',
    () => receiver.open(card, active: () => active),
  );
  await Future<void>.delayed(const Duration(milliseconds: 600));
  active = false;
  await cancelled;
  check(
    (await sender.withdraw(card)).cards.isEmpty,
    'offline revocation failed',
  );
  await control({'action': 'resume_partition', 'enabled': false});
  await blocked('revoked access after reconnection', () => receiver.open(card));
  check((await receiver.list()).cards.isEmpty, 'old grant remained listed');
  log(
    'PASS  offline cancel, local withdrawal, stale access denied after reconnect',
  );
  final pixel = File('$root/approved.png');
  pixel.writeAsBytesSync(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    ),
  );
  final item = await source.prepare(
    kind: AccessKind.ACCESS_READ,
    directory: '',
    target: 'approved.png',
    seconds: 300,
  );
  await source.allow(item.receipt);
  await ready(item.receipt);
  await sender.offer(source, item.receipt);
  final image = (await receiver.list()).cards.single;
  final bytes = (await receiver.open(image)).content;
  check(
    image.mediaType == 'image/png' &&
        bytes.length == image.bytes &&
        bytes.first == 137,
    'invalid PNG preview',
  );
  await source.revoke(item.receipt);
  await blocked('source privilege withdrawn', () => receiver.open(image));
  check((await receiver.list()).cards.isEmpty, 'revoked preview visible');
  final sorted = await source.prepare(
    kind: AccessKind.ACCESS_SORT,
    directory: privateFile.parent.path,
    target: privateFile.uri.pathSegments.last,
  );
  await source.allow(sorted.receipt);
  await ready(sorted.receipt);
  await sender.offer(source, sorted.receipt);
  final result = (await receiver.list()).cards.single;
  check(
    result.kind == AccessKind.ACCESS_SORT &&
        !result.name.contains(privateFile.uri.pathSegments.last),
    'command revealed the source',
  );
  final output = await receiver.open(result);
  check(
    utf8.decode(output.content) == 'line two\n$marker\n',
    'unexpected sorted result',
  );
  await control({'action': 'restart', 'host': 'A'});
  await findAgent(b, '资料方');
  await blocked('restart of expired share', () => receiver.open(result));
  check((await receiver.list()).cards.isEmpty, 'restart resurrected a preview');
  final audit = await control({'action': 'account_audit'}) as Map;
  check(
    (audit['violations'] as List).isEmpty && (audit['frames'] as int) > 0,
    'account channel audit failed',
  );
  log(
    'PASS  sanitized image and command result, underlying grant revocation, restart retirement, account audit',
  );
}
