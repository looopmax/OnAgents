part of 'controller_smoke.dart';

// One foreground controller and one execution Host. In particular, two
// members on the same device must not be collapsed into a single route.
Future<void> _exercisePhoneDesktop(
  ConversationClient phone,
  ConversationClient desktop,
  _Port port,
  Future<dynamic> Function([Map<String, dynamic>?]) control,
) async {
  final real = Platform.environment['ONAGENTS_TEST_GGUF']?.isNotEmpty ?? false;
  await save(desktop, '联测助手');
  await desktop.request(
    ConversationCommand(
      action: ConversationAction.SAVE_AGENT,
      thread: 'agent/review',
      agent: ChatAgent(
        id: 'review',
        role: '校对',
        style: 'auto',
        member: Member(name: '校对', avatar: 3, instructions: '只用一句中文回答。'),
      ),
    ),
  );

  Future<AccountDirectory> locate() =>
      until<AccountDirectory>('one desktop, two members', () async {
        final dir = (await phone.read('')).accountDirectory;
        return dir.ready &&
                dir.devices.length == 1 &&
                dir.devices.single.online &&
                dir.devices.single.agents.length == 2
            ? dir
            : null;
      }, seconds: 90);
  final directory = await locate();
  final pc = directory.devices.single;
  String member(String name) =>
      'remote/${pc.agents.singleWhere((p) => p.name == name).id}';
  final writer = member('联测助手'), review = member('校对');
  check(
    writer != review && pc.agents.every((m) => m.deviceId == pc.id),
    'two members on one Host share a route',
  );
  await until<bool>('phone in desktop directory', () async {
    final dir = (await desktop.read('')).accountDirectory;
    return dir.ready &&
            dir.devices.length == 1 &&
            dir.devices.single.id == directory.localDeviceId &&
            dir.devices.single.online &&
            dir.devices.single.agents.isEmpty
        ? true
        : null;
  }, seconds: 80);
  log(
    'PASS  phone and desktop discovered each other, both Agents belong to the desktop',
  );

  const group = 'group/paired';
  Future<ConversationView> waitFor(
    ConversationClient client,
    String thread,
    int count,
  ) => until<ConversationView>('posted $thread x$count', () async {
    if (thread == group &&
        !(await client.read('')).groups.any((g) => g.id == 'paired')) {
      return null;
    }
    final v = await client.read(thread);
    if (v.messages.length < count || v.pending != 0) return null;
    check(
      v.messages.length == count &&
          v.messages.every(
            (m) => m.state == ChatState.POSTED && m.text.trim().isNotEmpty,
          ),
      'unexpected thread count or message state',
    );
    return v;
  }, seconds: real ? 250 : 90);

  const first = '请记住代号蓝松，只回答“记住了”。';
  await phone.send(writer, first, id: phone.newId());
  final initial = await waitFor(phone, writer, 2);
  check(initial.messages.last.author == writer, 'wrong DM author');
  await port.suspend();
  port.resumeSync();
  await port.sync();
  final restored = await locate();
  check(
    restored.localDeviceId == directory.localDeviceId &&
        restored.devices.single.id == pc.id,
    'resume changed account routing',
  );
  const next = '刚才的代号是什么？请只回复两个汉字。';
  await phone.send(writer, next, id: phone.newId());
  final dm = await waitFor(phone, writer, 4);
  check(
    dm.messages.last.author == writer &&
        dm.messages[1].text == initial.messages.last.text,
    'lost history or wrong author',
  );
  if (real) {
    check(
      dm.messages.last.text.contains('蓝松'),
      'model did not recall the test code',
    );
    check(
      await control({'action': 'inferences'}) == 0,
      'unexpected HTTP inference',
    );
  } else {
    final context = (await control({'action': 'texts'}) as List).join();
    check(
      context.contains(first) &&
          context.contains(next) &&
          await control({'action': 'inferences'}) == 2,
      'context or request count incorrect',
    );
  }
  log(
    'PASS  two phone DM turns across a foreground restart, correct context and desktop reply',
  );

  Future<void> updateMembers(List<String> routes, int revision) async {
    await phone.request(
      ConversationCommand(
        action: ConversationAction.SAVE_GROUP,
        thread: group,
        group: ChatGroup(
          id: 'paired',
          name: '联测组',
          revision: revision,
          agentIds: routes,
          lead: routes.first,
        ),
      ),
    );
  }

  await updateMembers([writer, review], 0);
  await phone.send(group, '请仅回复“蓝鹭”。', target: review, id: phone.newId());
  final onPhone = await waitFor(phone, group, 2);
  final onPC = await waitFor(desktop, group, 2);
  check(
    onPhone.messages.last.author == review &&
        onPC.messages.last.author == 'review' &&
        onPC.messages.last.text == onPhone.messages.last.text,
    'incorrect desktop mention',
  );
  await desktop.send(group, '请仅回复“收到”。', target: 'writer', id: desktop.newId());
  final a = await waitFor(phone, group, 4);
  final b = await waitFor(desktop, group, 4);
  // sequence is a local SQLite cursor across all threads. Compare order
  // within each device, then compare every row using the desktop's IDs.
  final ids = {writer: 'writer', review: 'review', '': ''};
  for (var i = 0; i < a.messages.length; i++) {
    final left = a.messages[i], right = b.messages[i];
    if (i > 0) {
      check(
        left.sequence > a.messages[i - 1].sequence &&
            right.sequence > b.messages[i - 1].sequence,
        'out-of-order group row $i',
      );
    }
    check(left.text == right.text, 'different group body in row $i');
    check(
      ids[left.author] == right.author && ids[left.target] == right.target,
      'wrong member or target in row $i',
    );
  }
  check(
    a.messages.last.author == writer && b.messages.last.author == 'writer',
    'wrong author for return mention',
  );
  log(
    'PASS  phone created a two-member group, phone and desktop each mentioned a different Agent',
  );

  await updateMembers([writer], 1);
  await until<bool>('updated group membership on the execution Host', () async {
    final g = (await desktop.read(group)).groups.single;
    return g.revision == 2 &&
            g.agentIds.length == 1 &&
            g.agentIds.single == 'writer'
        ? true
        : null;
  });
  var denied = false;
  try {
    await phone.send(group, '已移除的成员不可接收。', target: review, id: phone.newId());
  } on ChatFailure {
    denied = true;
  }
  check(
    denied &&
        (await phone.read(group)).messages.length == 4 &&
        (await desktop.read(group)).messages.length == 4,
    'removed member accepted a mention',
  );
  // The desktop client goes away after submitting a goal. Only its independent
  // Harness and an explicitly invited, agent-less phone are used until acceptance.
  const takeover = 'group/takeover';
  Future<void> shareWithPhone(int revision, bool share) async {
    await desktop.request(
      ConversationCommand(
        action: ConversationAction.SAVE_GROUP,
        thread: takeover,
        group: ChatGroup(
          id: 'takeover',
          revision: revision,
          name: '移动审阅',
          agentIds: ['writer', 'review'],
          lead: 'writer',
          controllers: share ? [directory.localDeviceId] : [],
        ),
      ),
    );
  }

  await shareWithPhone(0, false);
  await desktop.send(takeover, '不向后来设备同步的旧消息', id: desktop.newId());
  await shareWithPhone(1, true);
  final initialRun = await desktop.request(
    ConversationCommand(
      action: ConversationAction.START_GOAL,
      thread: takeover,
      text: '用两句话介绍观星活动。',
    ),
  );
  final ready = await until<ConversationView>(
    'mobile attendee received result',
    () async {
      if (!(await phone.read('')).groups.any((g) => g.id == 'takeover')) {
        return null;
      }
      final v = await phone.read(takeover, visibleThrough: 0);
      return v.goal.state == GoalState.GOAL_SUCCEEDED &&
              v.goal.editions.isNotEmpty
          ? v
          : null;
    },
    seconds: real ? 400 : 110,
  );
  check(
    ready.goal.id == initialRun.goal.id &&
        ready.messages.length == 4 &&
        ready.messages.last.resultGoalId == ready.goal.id &&
        ready.messages.last.resultVersion == 1 &&
        ready.messages.last.text == ready.goal.editions.single.body,
    'phone received a private pre-invite row or a wrong edition',
  );
  final request = ConversationCommand(
    action: ConversationAction.ACCEPT_GOAL,
    thread: takeover,
    goalId: ready.goal.id,
    goalVersion: 1,
  );
  final id = phone.newId();
  await phone.request(request, id: id);
  await port.suspend();
  port.resumeSync();
  await port.sync();
  await locate();
  await phone.request(request, id: id);
  await until<bool>('mobile acceptance committed', () async {
    final v = await phone.read(takeover, visibleThrough: 0);
    return v.goal.accepted &&
            v.messages.length == 5 &&
            v.messages.last.state == ChatState.POSTED
        ? true
        : null;
  }, seconds: 100);
  final reopened = await desktop.read(takeover);
  check(
    reopened.goal.accepted &&
        reopened.messages.length == 6 &&
        reopened.messages.where((m) => m.resultVersion == 1).length == 1 &&
        reopened.messages.where((m) => m.text == '已验收第 1 版成果').length == 1,
    'returning client saw duplicate results or missing acceptance',
  );
  await shareWithPhone(2, false);
  await until<bool>(
    'removed mobile review device',
    () async =>
        (await phone.read(
          takeover,
        )).groups.singleWhere((g) => g.id == 'takeover').archived
        ? true
        : null,
  );
  log(
    'PASS  desktop Harness completed without client polling, invited phone accepted once after resume, old rows stayed private',
  );

  final audit = await control({'action': 'account_audit'}) as Map;
  final observed = (audit['observed'] as List).cast<String>().toSet();
  check(
    observed.containsAll({'device', 'sealed live frame'}) &&
        audit['rows'] == 0 &&
        (audit['violations'] as List).isEmpty,
    'account requests were missing or exposed private text',
  );
  log(
    'PASS  removal keeps the other Agent on the same Host, rejects stale mentions and preserves history',
  );
}

Future<void> _exercisePhoneResume(
  ConversationClient phone,
  ConversationClient desktop,
  Future<dynamic> Function([Map<String, dynamic>?]) control,
) async {
  await save(desktop, '接续编辑');
  final catalog = await until<AccountDirectory>(
    'published desktop member',
    () async {
      final d = (await phone.read('')).accountDirectory;
      return d.ready && d.devices.any((p) => p.online && p.agents.isNotEmpty)
          ? d
          : null;
    },
  );
  final remote = 'remote/${catalog.devices.single.agents.single.id}';
  const local = 'agent/writer';
  await phone.read(remote);
  Future<ConversationView> update(
    ConversationClient c,
    String t,
    ResumeEdit e,
  ) => c.request(
    ConversationCommand(
      action: ConversationAction.UPDATE_CHAT_RESUME,
      thread: t,
      resumeEdit: e,
    ),
  );
  await update(phone, remote, ResumeEdit(operation: 'select'));
  await until<bool>('foreground phone selected member on desktop', () async {
    final v = await desktop.read('');
    return v.lastThread == local && v.chatResume.selectionVersion.isNotEmpty
        ? true
        : null;
  });
  for (final c in [desktop, phone]) {
    await update(c, '', ResumeEdit(operation: 'drafts', allowDrafts: true));
  }
  await phone.draft(
    remote,
    '尚未发送的手机草稿',
    base: (await phone.read(
      remote,
      preserveSelection: true,
    )).chatResume.draftBase,
  );
  await until<bool>(
    'mobile ABI draft resumes on desktop',
    () async =>
        (await desktop.read(local, preserveSelection: true)).draft ==
            '尚未发送的手机草稿'
        ? true
        : null,
  );
  final d = await desktop.read(local, preserveSelection: true);
  await desktop.draft(local, '回到桌面编辑', base: d.chatResume.draftBase);
  await until<bool>(
    'desktop returns draft to mobile ABI',
    () async =>
        (await phone.read(remote, preserveSelection: true)).draft == '回到桌面编辑'
        ? true
        : null,
  );
  check(
    await control({'action': 'inferences', 'host': 'B'}) == 0,
    'continuity sent a model request',
  );
  log(
    'PASS  mobile C ABI foreground controller and desktop Host, selection, opt-in draft both directions, zero model requests',
  );
}
