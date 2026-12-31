part of 'account_smoke.dart';

Future<void> exerciseArchives(
  ConversationClient a,
  ConversationClient b,
  ConversationClient c,
  Future<dynamic> Function(Map<String, dynamic>) control,
) async {
  final tmp = await Directory.systemTemp.createTemp('oa-archive-');
  const old =
      '0101010101010101010101010101010101010101010101010101010101010101';
  const next =
      '0202020202020202020202020202020202020202020202020202020202020202';
  final path = '${tmp.path}/family.onabackup';
  Future<Reply> ask(
    ConversationClient client,
    ArchiveAction action, {
    String secret = old,
    String? file,
    String? id,
    String? newCode,
    bool retire = false,
  }) => client.transport.request(
    Command(
      version: protocolVersion,
      commandId: client.newId(),
      operation: Operation.ACCOUNT_BACKUP,
      archive: ArchiveControl(
        action: action,
        owner: client.owner,
        path: file,
        archiveId: id,
        recoveryCode: action == ArchiveAction.ARCHIVE_LIST ? null : secret,
        newCode: newCode,
        retireOrigin: retire,
      ),
    ),
  );
  Future<void> denied(Future<Reply> call, String label) async {
    final r = await call;
    check(r.error.isNotEmpty && !r.hasArchive(), label);
  }

  try {
    await save(a, '主编');
    await a.request(
      ConversationCommand(
        action: ConversationAction.SAVE_AGENT,
        thread: 'agent/reviewer',
        agent: ChatAgent(
          id: 'reviewer',
          role: '校对',
          member: Member(name: '校对', instructions: '不得导出的私密指令'),
          style: 'auto',
        ),
      ),
    );
    await a.request(
      ConversationCommand(
        action: ConversationAction.SAVE_GROUP,
        thread: 'group/archive',
        group: ChatGroup(
          id: 'archive',
          name: '合成档案群',
          lead: 'writer',
          agentIds: ['writer', 'reviewer'],
        ),
      ),
    );
    await a.draft('agent/writer', '未发送的私稿');
    await control({'action': 'archive_seed'});
    await until<bool>('enrolled source and destination', () async {
      final dirs = await Future.wait([roster(a), roster(b), roster(c)]);
      return dirs.every((d) => d.ready && d.localDeviceId.isNotEmpty)
          ? true
          : null;
    });
    check((await b.read('')).agents.isEmpty, 'target not a fresh Host');
    final created = await ask(a, ArchiveAction.ARCHIVE_CREATE, file: path);
    check(created.hasArchive(), 'export failed ${created.error}');
    final id = created.archive.archiveId;
    await control({"action": "offline", "host": "A"});
    final cipher = await File(path).readAsBytes();
    check(
      !utf8.decode(cipher, allowMalformed: true).contains('合成成果'),
      'plaintext export',
    );
    await denied(
      ask(b, ArchiveAction.ARCHIVE_RESTORE, file: path, secret: next),
      'wrong code',
    );
    await denied(
      ask(c, ArchiveAction.ARCHIVE_RESTORE, file: path),
      'different account',
    );
    final bad = File('${tmp.path}/damaged.onabackup');
    final damaged = List<int>.of(cipher);
    damaged[damaged.length - 1] ^= 1;
    await bad.writeAsBytes(damaged);
    await denied(
      ask(b, ArchiveAction.ARCHIVE_RESTORE, file: bad.path),
      'damaged bytes',
    );
    final restored = await ask(b, ArchiveAction.ARCHIVE_RESTORE, file: path);
    check(restored.hasArchive(), 'restore failed ${restored.error}');
    final rows = restored.archive.entries;
    check(
      rows.any((r) => r.kind == 'member' && r.title == '校对') &&
          rows.any((r) => r.title == '主编'),
      'member mapping lost',
    );
    check(
      rows.any(
            (r) =>
                r.body == '合成成果第1版' && r.goalId == 'artifact' && r.version == 1,
          ) &&
          rows.any(
            (r) =>
                r.body == '合成成果第2版' && r.goalId == 'artifact' && r.version == 2,
          ),
      'versioned references lost',
    );
    check(
      !rows.toString().contains('私密指令') &&
          !rows.toString().contains('未发送的私稿') &&
          (await b.read('')).groups.isEmpty,
      'private scope or active grant migrated',
    );
    final rotation = await ask(
      b,
      ArchiveAction.ARCHIVE_ROTATE,
      id: id,
      newCode: next,
      retire: true,
    );
    check(rotation.hasArchive(), 'rotation failed ${rotation.error}');
    await denied(ask(b, ArchiveAction.ARCHIVE_READ, id: id), 'old code');
    await control({"action": "online", "host": "A"});
    await denied(
      ask(a, ArchiveAction.ARCHIVE_RESTORE, file: path, secret: next),
      'retired device with new code',
    );
    check(
      (await ask(
            b,
            ArchiveAction.ARCHIVE_READ,
            id: id,
            secret: next,
          )).archive.total ==
          restored.archive.total,
      'new code lost archive',
    );
    check(
      (await ask(
        b,
        ArchiveAction.ARCHIVE_LIST,
      )).archive.restoredIds.contains(id),
      'missing restored file',
    );
    await denied(
      ask(
        a,
        ArchiveAction.ARCHIVE_CREATE,
        file: '${tmp.path}/lost.onabackup',
        secret: next,
      ),
      'retired device could create',
    );
    check(
      !await File('${tmp.path}/lost.onabackup').exists(),
      'unauthorized export created',
    );
    final reconnect = await control({"action": "archive_reconnect"}) as Map;
    check(
      reconnect["A"]["edge"] == 403 &&
          reconnect["A"]["directory"] == 0 &&
          reconnect["B"]["edge"] == 200 &&
          reconnect["B"]["directory"] > 0 &&
          reconnect["reregistration_rejected"] == true,
      "restarted device or its cached login regained access: $reconnect",
    );
    final audit = await control({"action": "account_audit"}) as Map;
    check(
      (audit["violations"] as List).isEmpty,
      "plaintext leaked to an account request",
    );
    log(
      'PASS  3 isolated Hosts, new-device history, memberships, 2 linked editions, wrong account/code, corrupted file, key rotation, idempotent restore and restarted retired origin',
    );
  } finally {
    await tmp.delete(recursive: true);
  }
}
