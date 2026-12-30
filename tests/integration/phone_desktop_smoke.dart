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
  final audit = await control({'action': 'account_audit'}) as Map;
  final observed = (audit['observed'] as List).cast<String>().toSet();
  check(
    observed.containsAll({'device', 'agent-chat-v1', 'agent-group-v1'}) &&
        (audit['violations'] as List).isEmpty,
    'account requests were missing or exposed private text',
  );
  log(
    'PASS  removal keeps the other Agent on the same Host, rejects stale mentions and preserves history',
  );
}
