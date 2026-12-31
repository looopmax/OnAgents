part of 'account_smoke.dart';

Future<void> exerciseResume(
  ConversationClient a,
  ConversationClient b,
  ConversationClient outsider,
  Future<dynamic> Function(Map<String, dynamic>) control,
) async {
  await Future.wait([save(a, '同名恢复'), save(b, '同名恢复')]);
  final peer = await findAgent(a, '同名恢复');
  final remote = 'remote/${peer.id}';
  const local = 'agent/writer';
  await a.read(remote);
  Future<ConversationView> peek(ConversationClient c, String t) =>
      c.read(t, preserveSelection: true);
  Future<ConversationView> edit(
    ConversationClient c,
    String t,
    ResumeEdit action,
  ) => c.request(
    ConversationCommand(
      action: ConversationAction.UPDATE_CHAT_RESUME,
      thread: t,
      resumeEdit: action,
    ),
  );
  Future<ConversationView> draftAt(
    ConversationClient c,
    String t,
    String text,
  ) async {
    final prev = await peek(c, t);
    return c.draft(t, text, base: prev.chatResume.draftBase);
  }

  if (Platform.environment['ONAGENTS_TEST_PEER_HOST']?.isNotEmpty == true) {
    check(
      !(await b.read(local)).hasChatResume(),
      'fixture peer is expected to be an earlier Host',
    );
    await edit(a, '', ResumeEdit(operation: 'drafts', allowDrafts: true));
    await draftAt(a, remote, 'only on upgraded A');
    await b.draft(local, 'legacy local B');
    await Future<void>.delayed(const Duration(seconds: 3));
    check(
      (await peek(a, remote)).draft == 'only on upgraded A' &&
          (await b.read(local)).draft == 'legacy local B',
      'legacy peer mixed drafts',
    );
    log(
      'PASS  earlier Host local draft survives upgraded peer; unsupported peer receives no draft',
    );
    return;
  }
  final initial = await peek(a, remote);
  check(
    initial.hasChatResume() && !initial.chatResume.draftsEnabled,
    'legacy privacy default changed',
  );
  await edit(a, remote, ResumeEdit(operation: 'select'));
  await until<bool>(
    'verified selection maps to existing local member',
    () async {
      final v = await peek(b, '');
      return v.lastThread == local && v.chatResume.selectionVersion.isNotEmpty
          ? true
          : null;
    },
  );
  await edit(a, remote, ResumeEdit(operation: 'position', message: 0));
  await until<bool>(
    'reading end resumes',
    () async => (await peek(b, local)).chatResume.hasAnchor() ? true : null,
  );
  await edit(a, '', ResumeEdit(operation: 'drafts', allowDrafts: true));
  await draftAt(a, remote, 'working private draft');
  await Future<void>.delayed(const Duration(seconds: 2));
  check((await peek(b, local)).draft.isEmpty, 'unconsented receiver got draft');
  await edit(b, '', ResumeEdit(operation: 'drafts', allowDrafts: true));
  final first = await until<ConversationView>(
    'bilaterally allowed draft',
    () async {
      final v = await peek(b, local);
      return v.draft == 'working private draft' ? v : null;
    },
  );
  check(first.chatResume.draftBase.isNotEmpty, 'missing version');
  await control({'action': 'resume_partition', 'enabled': true});
  try {
    await draftAt(a, remote, 'version A during disconnect');
    await draftAt(b, local, 'version B during disconnect');
  } finally {
    await control({'action': 'resume_partition', 'enabled': false});
  }
  final seen = await until<ConversationView>(
    'both offline versions preserved',
    () async {
      final v = await peek(b, local);
      return v.chatResume.conflicts.any((c) => c.kind == 'draft') ? v : null;
    },
  );
  final conflict = seen.chatResume.conflicts.singleWhere(
    (c) => c.kind == 'draft',
  );
  check(
    conflict.choices.map((v) => v.value).toSet().containsAll([
      'version A during disconnect',
      'version B during disconnect',
    ]),
    'lost an offline edit',
  );
  try {
    await b.send(local, 'must not send a conflicted draft', id: b.newId());
    throw StateError('conflicted draft entered inference');
  } on ChatFailure catch (e) {
    check(e.message.contains('先选择'), 'unexpected send refusal');
  }
  final choice = conflict.choices.singleWhere(
    (v) => v.value == 'version A during disconnect',
  );
  await edit(
    b,
    local,
    ResumeEdit(
      operation: 'resolve',
      kind: 'draft',
      revision: conflict.revision,
      keep: choice.version,
    ),
  );
  await until<bool>('resolved version converges', () async {
    final av = await peek(a, remote), bv = await peek(b, local);
    return av.draft == choice.value &&
            bv.draft == choice.value &&
            av.chatResume.conflicts.isEmpty &&
            bv.chatResume.conflicts.isEmpty
        ? true
        : null;
  });
  check(
    (await peek(outsider, '')).lastThread.isEmpty,
    'cross-account selection leaked',
  );
  check(
    await control({'action': 'inferences', 'host': 'A'}) == 0 &&
        await control({'action': 'inferences', 'host': 'B'}) == 0,
    'resume triggered model calls',
  );
  check(
    (await peek(a, remote)).messages.isEmpty &&
        (await peek(b, local)).messages.isEmpty,
    'resume produced transcript',
  );
  const group = 'group/resume';
  await a.request(
    ConversationCommand(
      action: ConversationAction.SAVE_GROUP,
      thread: group,
      group: ChatGroup(
        id: 'resume',
        name: '同账号阅读',
        agentIds: ['writer', remote],
        lead: 'writer',
      ),
    ),
  );
  await until<bool>(
    'shared group delivered',
    () async =>
        (await b.read('')).groups.any((g) => g.id == 'resume') ? true : null,
  );
  await a.send(group, 'first shared row', id: a.newId());
  await a.send(group, 'second shared row', id: a.newId());
  final bv = await until<ConversationView>('two group rows visible', () async {
    final v = await peek(b, group);
    return v.messages.length >= 2 ? v : null;
  });
  final av = await peek(a, group);
  final source = av.messages.singleWhere((r) => r.text == 'first shared row');
  final dest = bv.messages.singleWhere((r) => r.text == 'first shared row');
  await edit(
    a,
    group,
    ResumeEdit(operation: 'position', message: source.sequence),
  );
  await until<bool>('restore matching group message', () async {
    final v = await peek(b, group);
    return v.chatResume.hasAnchor() && v.chatResume.anchor == dest.sequence
        ? true
        : null;
  });
  log(
    'PASS  two desktop Hosts, third account isolation; verified same-name identity, default selection/reading, opt-in draft, network partition conflict, explicit resolution, zero model calls or draft posts; two explicit group messages anchor reading',
  );
}
