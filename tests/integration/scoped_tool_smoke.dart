// Run with dart run account_smoke.dart --scoped-tools <macOS Host>.
// Real desktop IPC and SIGKILL. No dependency on the user's login or files.
part of 'account_smoke.dart';

Future<void> exerciseScopedTools(
  ConversationClient a,
  ConversationClient b,
  String socket,
  Future<dynamic> Function(Map<String, dynamic>) control,
) async {
  if (!Platform.isMacOS) throw UnsupportedError('requires a macOS Host');
  final writer = await save(a, '本机编辑');
  final twin = await save(b, '本机编辑');
  ScopedToolClient forAgent(ConversationClient c, ChatAgent agent) =>
      ScopedToolClient.forAgent(
        c.transport,
        owner: c.owner,
        agentId: agent.id,
        revision: agent.revision,
      );
  var client = forAgent(a, writer);
  final other = forAgent(b, twin);
  final directory = (await client.list()).workspace;
  check(
    directory.isNotEmpty && directory != (await other.list()).workspace,
    'same local ID shared a directory',
  );
  final file = File('$directory/note.txt');
  final hostRoot = file.parent.parent.parent;
  Future<void> blocked(String reason, Future<dynamic> Function() op) async {
    try {
      await op();
    } on FormatException {
      return;
    }
    throw StateError('incorrectly allowed $reason');
  }

  Future<AccessReceipt> prepare(
    AccessKind kind, {
    String target = 'note.txt',
    String text = '',
    int seconds = 0,
    String directory = '',
  }) async {
    final item = await client.prepare(
      kind: kind,
      directory: directory,
      target: target,
      text: text,
      seconds: seconds,
    );
    check(
      item.items.any((r) => r.id == item.receipt) && item.content.isEmpty,
      'approval leaked content or mismatched receipt',
    );
    return item.items.singleWhere((r) => r.id == item.receipt);
  }

  Future<AccessReceipt> finish(String id) async {
    await client.allow(id);
    return until('tool completion', () async {
      final item = (await client.list(id)).items.firstWhere((e) => e.id == id);
      return item.phase == AccessPhase.ACCESS_RUNNING ? null : item;
    }, seconds: 12);
  }

  final first = await prepare(AccessKind.ACCESS_WRITE, text: 'z\na\n');
  check(
    !file.existsSync() && first.actor == '本机编辑',
    'PREPARE wrote file or actor missing',
  );
  await blocked('another Host', () => other.allow(first.id));
  await blocked('unapproved read', () => client.reveal(first.id));
  await client.refuse(first.id);
  await blocked('reuse of denied operation', () => client.allow(first.id));
  check(!file.existsSync(), 'refused write ran');
  final cancelled = await prepare(AccessKind.ACCESS_WRITE, text: 'discard');
  await client.revoke(cancelled.id);
  await blocked('revoked write', () => client.allow(cancelled.id));
  final write = await prepare(AccessKind.ACCESS_WRITE, text: 'z\na\n');
  final done = await finish(write.id);
  check(
    done.phase == AccessPhase.ACCESS_READY &&
        done.expires == 0 &&
        file.readAsStringSync() == 'z\na\n',
    'approved write failed',
  );
  await blocked('replay', () => client.allow(write.id));
  await blocked(
    'escape',
    () => prepare(AccessKind.ACCESS_READ, target: '../note.txt'),
  );
  await blocked(
    'Host-internal directory',
    () => prepare(
      AccessKind.ACCESS_WRITE,
      directory: hostRoot.path,
      target: 'forbidden.json',
    ),
  );
  await blocked(
    'non-public web',
    () => prepare(AccessKind.ACCESS_WEB, target: 'https://127.0.0.1'),
  );
  await blocked('symlink', () async {
    Link('$directory/link.txt').createSync(file.path);
    return prepare(AccessKind.ACCESS_READ, target: 'link.txt');
  });
  log(
    'PASS  scoped directory, explicit refusal, revocation, replay, traversal, link and HTTPS boundaries',
  );
  final read = await prepare(AccessKind.ACCESS_READ);
  await finish(read.id);
  final revealed = await client.reveal(read.id);
  check(
    utf8.decode(revealed.content) == 'z\na\n' &&
        revealed.mediaType == 'text/plain',
    'read receipt mismatch',
  );
  await blocked('reuse of a single preview', () => client.reveal(read.id));
  final sort = await prepare(AccessKind.ACCESS_SORT);
  final sorted = await finish(sort.id);
  check(
    sorted.phase == AccessPhase.ACCESS_READY &&
        sorted.command == '/usr/bin/sort' &&
        sorted.expires > 0,
    'isolated sort failed',
  );
  check(
    utf8.decode((await client.reveal(sort.id)).content) == 'a\nz\n',
    'sort output mismatch',
  );
  final timed = await prepare(AccessKind.ACCESS_READ, seconds: 300);
  await finish(timed.id);
  for (var i = 0; i < 2; i++) {
    check(
      utf8.decode((await client.reveal(timed.id)).content) == 'z\na\n',
      'wrong or unsafely forwarded output',
    );
  }
  await client.revoke(timed.id);
  await blocked('revoked timed preview', () => client.reveal(timed.id));
  final picture = File('$directory/pixel.png');
  picture.writeAsBytesSync(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    ),
  );
  final png = await prepare(AccessKind.ACCESS_READ, target: 'pixel.png');
  final decoded = await finish(png.id);
  check(
    decoded.phase == AccessPhase.ACCESS_READY &&
        (await client.reveal(png.id)).mediaType == 'image/png',
    'PNG decode failed',
  );
  picture.writeAsStringSync('<script>void(0)</script>');
  final fake = await prepare(AccessKind.ACCESS_READ, target: 'pixel.png');
  check(
    (await finish(fake.id)).phase == AccessPhase.ACCESS_FAILED,
    'non-image accepted as PNG',
  );
  log(
    'PASS  single-use sort, timed text, revoke, decoded image, rejected HTML disguised as PNG',
  );
  final changed = await prepare(AccessKind.ACCESS_REMOVE);
  file.writeAsStringSync('changed');
  check(
    (await finish(changed.id)).phase == AccessPhase.ACCESS_FAILED &&
        file.readAsStringSync() == 'changed',
    'replaced file removed',
  );
  final stale = await prepare(AccessKind.ACCESS_WRITE, text: 'obsolete grant');
  final renamed = await save(a, '编辑二', revision: writer.revision);
  await blocked('retired revision', () => client.allow(stale.id));
  client = forAgent(a, renamed);
  await blocked('reuse after revision change', () => client.allow(stale.id));
  final overwrite = await prepare(AccessKind.ACCESS_WRITE, text: 'confirmed');
  check(
    (await finish(overwrite.id)).phase == AccessPhase.ACCESS_READY &&
        File('$directory/${overwrite.recovery}').readAsStringSync() ==
            'changed',
    'overwrite did not preserve previous version',
  );
  final pending = await prepare(AccessKind.ACCESS_REMOVE);
  file.writeAsStringSync('after completion');
  await control({'action': 'restart', 'host': 'A'});
  final journal = await until('restored tool journal', () async {
    try {
      return await client.list();
    } on Exception {
      return null;
    }
  });
  check(
    journal.items.any(
          (r) => r.id == pending.id && r.phase == AccessPhase.ACCESS_EXPIRED,
        ) &&
        journal.items.any(
          (r) => r.id == overwrite.id && r.phase == AccessPhase.ACCESS_READY,
        ),
    'crash lost or resumed a grant',
  );
  await blocked('restart of pending action', () => client.allow(pending.id));
  await blocked(
    'restart of completed action',
    () => client.allow(overwrite.id),
  );
  check(
    file.readAsStringSync() == 'after completion',
    'restart replayed side effect',
  );
  final remove = await prepare(AccessKind.ACCESS_REMOVE);
  check(
    (await finish(remove.id)).phase == AccessPhase.ACCESS_READY &&
        !file.existsSync() &&
        File('$directory/${remove.recovery}').readAsStringSync() ==
            'after completion',
    'remove did not preserve original',
  );
  log(
    'PASS  file-version binding, agent revisions, SIGKILL recovery, no replay, remove with backup',
  );

  final second = (await a.request(
    ConversationCommand(
      action: ConversationAction.SAVE_AGENT,
      thread: 'agent/reader',
      agent: ChatAgent(
        id: 'reader',
        role: '编辑',
        style: 'auto',
        member: Member(name: '编辑二', avatar: 3, instructions: '只读'),
      ),
    ),
  )).agents.firstWhere((p) => p.id == 'reader');
  final colleague = forAgent(a, second);
  final theirDir = (await colleague.list()).workspace;
  check(
    theirDir != directory && (await colleague.list()).items.isEmpty,
    'local members share approvals',
  );
  await blocked(
    'cross-member directory',
    () => prepare(AccessKind.ACCESS_WRITE, directory: theirDir),
  );
  await blocked('cross-member receipt', () => colleague.list(write.id));
  await ok(
    socket,
    command(
      Operation.SAVE_MEMBER,
      member: Member(name: '本机任务', instructions: '简洁回复', avatar: 1),
    ),
  );
  final recipient = (await ok(
    socket,
    command(Operation.SYNC),
  )).snapshot.taskRecipient.binding;
  final start = selected(
    await ok(
      socket,
      command(Operation.START, text: '核对一次任务权限', expectedRecipient: recipient),
    ),
  );
  final idle = await waitFor(
    socket,
    (r) => r.snapshot.selected.row.revision > start.row.revision,
    'local task complete',
  );
  final row = idle.snapshot.selected.row;
  final task = ScopedToolClient.forTask(
    a.transport,
    taskId: row.id,
    revision: row.revision,
  );
  final own = await task.list();
  check(
    !{directory, theirDir}.contains(own.workspace) && own.items.isEmpty,
    'task scope not separate',
  );
  await blocked('task reads agent receipt', () => task.list(write.id));
  final op = await task.prepare(
    kind: AccessKind.ACCESS_WRITE,
    directory: '',
    target: 'draft.md',
    text: 'task only',
  );
  await task.allow(op.receipt);
  check(
    File('${own.workspace}/draft.md').readAsStringSync() == 'task only',
    'task-local output missing',
  );
  log(
    'PASS  same-name agents and independent local task have different grants, files and receipts',
  );
}
