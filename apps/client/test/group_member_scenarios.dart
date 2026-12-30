part of 'workspace_test.dart';

_ChatLink _groupAcrossHosts({bool guest = false}) {
  final link = _withSharedGroup();
  final group = link.groups.single;
  for (final host in ['studio1', 'studio2']) {
    final device = AccountDevice(
      id: host,
      hostId: host,
      name: '工作站',
      online: true,
      activity: DeviceActivity.ACTIVITY_BUSY,
    );
    link.directory.devices.add(device);
    for (final suffix in ['a', 'b']) {
      final member = AccountAgent(
        id: '$host$suffix',
        deviceId: host,
        name: '同名',
      );
      device.agents.add(member);
      group.agentIds.add('remote/${member.id}');
      group.participants.add(member);
    }
  }
  if (guest) group.homeDeviceId = 'studio1';
  return link;
}

ChatGoal _inProgress({required int deadline}) => ChatGoal(
  id: 'goal1',
  state: GoalState.GOAL_ACTIVE,
  objective: '规划一次采集',
  current: 1,
  deadline: deadline,
  steps: [
    GoalStep(
      memberId: 'one',
      name: '阿墨',
      role: GoalRole.GOAL_PLAN,
      resultSeq: 1,
    ),
    GoalStep(
      memberId: 'remote/studio1a',
      name: '同名',
      role: GoalRole.GOAL_CONTRIBUTE,
    ),
    GoalStep(memberId: 'two', name: '小芽', role: GoalRole.GOAL_CONTRIBUTE),
    GoalStep(memberId: 'one', name: '阿墨', role: GoalRole.GOAL_SYNTHESIZE),
  ],
);

Finder _phase(String id, String text) => find.descendant(
  of: find.byKey(ValueKey('group-member-$id')),
  matching: find.text(text),
);

void _groupMemberTests() {
  for (final size in [const Size(390, 790), const Size(1280, 840)]) {
    testWidgets('从当前调度设备转交给无智能体的手机并核对状态 $size', (t) async {
      final link = _withSharedGroup()..supportsTransfer = true;
      link.groups.single.controllers.add('phone');
      link.directory.devices.add(
        AccountDevice(
          id: 'phone',
          name: '随身设备',
          platform: 'android',
          online: true,
        ),
      );
      await _start(t, link, size: size);
      await t.enterText(_input, '交接期间的草稿');
      await _tap(t, find.byTooltip('群成员'));
      expect(find.byKey(const ValueKey('group-host-phone')), findsOneWidget);
      expect(find.text('仅参与群聊和验收'), findsOneWidget);
      final button = find.byKey(const ValueKey('show-transfer'));
      await t.ensureVisible(button);
      await _tap(t, button);
      final confirm = find.byKey(const ValueKey('confirm-transfer'));
      expect(t.widget<FilledButton>(confirm).onPressed, isNull);
      await _tap(t, find.byKey(const ValueKey('transfer-to-phone')));
      await t.ensureVisible(confirm);
      await _tap(t, confirm);
      expect(link.moves.single.target, 'phone');
      expect(link.moves.single.groupRevision, 1);
      expect(find.textContaining('准备转交给'), findsOneWidget);
      expect(link.drafts[_shared], '交接期间的草稿');
      expect(link.sent, isEmpty);
      link.transfer!.expired = true;
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(find.textContaining('设备确认超时'), findsOneWidget);
      expect(link.moves.length, 1);
      expect(t.takeException(), isNull);
      await _close(t);
    });
  }

  testWidgets('离线成员、旧版本和非调度设备不能触发转交', (t) async {
    final link = _groupAcrossHosts()..supportsTransfer = true;
    link.directory.devices.first.online = false;
    await _start(t, link);
    await _tap(t, find.byTooltip('群成员'));
    final button = find.byKey(const ValueKey('show-transfer'));
    await t.ensureVisible(button);
    expect(t.widget<TextButton>(button).onPressed, isNull);
    expect(find.textContaining('等待群内所有设备在线'), findsOneWidget);
    link.groups.single.homeDeviceId = 'studio1';
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(button, findsNothing);
    expect(link.moves, isEmpty);
    await _close(t);
  });

  testWidgets('group members distinguish busy Hosts from active Agents', (
    t,
  ) async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final link = _groupAcrossHosts()..goal = _inProgress(deadline: now + 360);
    await _start(t, link);
    await _tap(t, find.byTooltip('群成员'));
    expect(find.byType(GroupMembers), findsOneWidget);
    expect(find.text('群成员 · 6'), findsOneWidget);
    expect(find.text('工作站 · studio1'), findsOneWidget);
    expect(find.text('工作站 · studio2'), findsOneWidget);
    expect(find.byKey(const ValueKey('group-host-studio1')), findsOneWidget);
    expect(find.byKey(const ValueKey('group-host-studio2')), findsOneWidget);
    expect(_phase('remote/studio1a', '忙碌'), findsOneWidget);
    expect(_phase('remote/studio1b', '空闲'), findsOneWidget);
    expect(_phase('remote/studio2a', '空闲'), findsOneWidget);
    expect(_phase('one', '等待协助'), findsOneWidget);
    expect(_phase('two', '待协作'), findsOneWidget);
    final state = t.widget<ThreadPane>(find.byType(ThreadPane)).state;
    final expired = GroupActivity(state, at: now + 360);
    expect(expired.goalNeedsSync, isTrue);
    expect(expired.member('remote/studio1a').phase, MemberPhase.syncing);
    link.goal!.current = 2;
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(_phase('remote/studio1a', '空闲'), findsOneWidget);
    expect(_phase('two', '忙碌'), findsOneWidget);
    link.goal!.current = 3;
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(_phase('one', '忙碌'), findsOneWidget);
    expect(find.textContaining('汇总成果'), findsWidgets);
    link.goal!.state = GoalState.GOAL_STOPPED;
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(GroupMembers), matching: find.text('空闲')),
      findsNWidgets(6),
    );
    await _tap(t, find.byTooltip('关闭成员栏'));
    expect(find.byType(GroupMembers), findsNothing);
    expect(t.takeException(), isNull);
    await _close(t);
  });

  testWidgets('group members and relayed messages use the same public avatar', (
    t,
  ) async {
    final link = _groupAcrossHosts(guest: true);
    link.directory.devices.first.agents.first.avatar = 4;
    link.messages[_shared]!.single
      ..author = 'remote/studio1a'
      ..name = '同名'
      ..avatar = 2;
    await _start(t, link);
    await _tap(t, find.byTooltip('群成员'));
    for (final owner in [
      find.byType(ThreadPane),
      find.byKey(const ValueKey('group-member-remote/studio1a')),
    ]) {
      final portrait = find.descendant(
        of: owner,
        matching: find.byType(Avatar),
      );
      expect(t.widget<Avatar>(portrait).style, 4);
    }
    expect(t.takeException(), isNull);
    await _close(t);
  });

  testWidgets(
    'group members drop stale progress after a deadline or missed heartbeat',
    (t) async {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final link = _groupAcrossHosts(guest: true)
        ..goal = _inProgress(deadline: now + 360);
      link.directory.devices.first.lastSeenAt = now;
      await _start(t, link);
      await _tap(t, find.byTooltip('群成员'));
      final state = t.widget<ThreadPane>(find.byType(ThreadPane)).state;
      final stale = GroupActivity(state, at: now + 51);
      expect(stale.member('remote/studio1a').phase, MemberPhase.offline);
      expect(stale.member('one').phase, MemberPhase.syncing);
      expect(stale.goalNeedsSync, isTrue);
      expect(GroupActivity(state, at: now).nextExpiry, now + 51);
      link.goal!.deadline = now - 1;
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      expect(_phase('remote/studio1a', '待同步'), findsOneWidget);
      expect(find.textContaining('协作进度待同步'), findsOneWidget);
      await _tap(t, find.text('查看分工'));
      expect(find.textContaining('进行中'), findsNothing);
      expect(find.textContaining(' · 待同步'), findsWidgets);
      await _tap(t, find.text('关闭'));
      expect(t.takeException(), isNull);
      await _close(t);
    },
  );

  testWidgets(
    'group members, sidebar and composer agree on expired Host activity',
    (t) async {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final link = _groupAcrossHosts(guest: true);
      final home = link.directory.devices.first..lastSeenAt = now - 60;
      await _start(t, link);
      await _tap(t, find.byTooltip('群成员'));
      final state = t.widget<ThreadPane>(find.byType(ThreadPane)).state;
      void check(String expected, {bool reachable = false}) {
        expect(_phase('remote/studio1a', expected), findsOneWidget);
        expect(state.canPostGroup, isTrue);
        expect(state.canAddressMember("remote/studio1a"), isTrue);
        expect(state.memberOnline('remote/studio1a'), reachable);
        expect(
          state.devices.firstWhere((d) => d.id == 'studio1').status,
          reachable ? '忙碌' : expected,
        );
        if (!reachable) {
          expect(state.groupPauseReason, contains(expected));
          expect(state.groupPauseReason, contains('仅在本机排队'));
        }
      }

      check('离线');
      home
        ..activity = DeviceActivity.ACTIVITY_SUSPENDING
        ..lastSeenAt = now - 860;
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      check('休眠');
      home.lastSeenAt = now - 920;
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      check('离线');
      home
        ..activity = DeviceActivity.ACTIVITY_BUSY
        ..lastSeenAt = now;
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      check('空闲', reachable: true);
      expect(link.sent, isEmpty);
      expect(t.takeException(), isNull);
      await _close(t);
    },
  );

  testWidgets(
    'group members distinguish local replies, reviews and waiting for a peer',
    (t) async {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final link = _groupAcrossHosts()
        ..activeReply = 1
        ..busyThread = _shared;
      final row = link.messages[_shared]!.single;
      row
        ..state = ChatState.GENERATING
        ..created = now;
      await _start(t, link);
      await _tap(t, find.byTooltip('群成员'));
      expect(_phase('one', '忙碌'), findsOneWidget);
      expect(_phase('one', '负责人 · 正在回复'), findsOneWidget);
      row
        ..state = ChatState.REMOTE_PENDING
        ..author = 'remote/studio2a';
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      expect(_phase('remote/studio2a', '等待回复'), findsOneWidget);
      expect(_phase('remote/studio2b', '空闲'), findsOneWidget);
      final state = t.widget<ThreadPane>(find.byType(ThreadPane)).state;
      expect(
        GroupActivity(state, at: now + 300).member('remote/studio2a').phase,
        MemberPhase.syncing,
      );
      row.state = ChatState.POSTED;
      link
        ..activeReply = 0
        ..busyThread = ''
        ..review = GoalReview(
          id: 'confirm',
          groupRevision: 1,
          expires: now + 200,
        );
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      expect(_phase('one', '等待协助'), findsOneWidget);
      expect(_phase('one', '负责人 · 等你确认目标'), findsOneWidget);
      expect(
        GroupActivity(state, at: now + 201).member('one').phase,
        MemberPhase.idle,
      );
      expect(t.takeException(), isNull);
      await _close(t);
    },
  );

  testWidgets(
    'group members retire pending state after a decline, pause or removal',
    (t) async {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final link = _groupAcrossHosts(guest: true);
      link.messages[_shared]!.single
        ..author = ''
        ..target = 'remote/studio2a'
        ..created = now;
      await _start(t, link);
      await _tap(t, find.byTooltip('群成员'));
      expect(_phase('remote/studio2a', '等待回复'), findsOneWidget);
      link.directory.devices.last.agents.removeAt(0);
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(_phase('remote/studio2a', '未开放'), findsOneWidget);
      link.directory
        ..ready = false
        ..syncPaused = true;
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(_phase('remote/studio2b', '待同步'), findsOneWidget);
      link.groups.single.archived = true;
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(_phase('remote/studio2b', '已归档'), findsOneWidget);
      expect(t.takeException(), isNull);
      await _close(t);
    },
  );

  testWidgets('group members on a phone never read a covered conversation', (
    t,
  ) async {
    final link = _groupAcrossHosts(guest: true);
    await _start(t, link, size: const Size(390, 740));
    await _tap(t, find.byTooltip('群成员'));
    link.messages[_shared]!.add(_groupRow(2));
    link.unread[_shared] = 1;
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(link.confirmed, [1]);
    await _tap(t, find.byTooltip('关闭成员栏'));
    expect(link.confirmed, [1, 2]);
    expect(t.takeException(), isNull);
    await _close(t);
  });

  testWidgets(
    'group members reflow keeps a reader at the end and a history reader in place',
    (t) async {
      final link = _withSharedGroup(count: 14);
      for (final row in link.messages[_shared]!) {
        row.text = '一段需要随窗口宽度自动换行的回复。' * 5;
      }
      await _start(t, link, size: const Size(1240, 760));
      final list = find
          .descendant(
            of: find.byType(ThreadPane),
            matching: find.byType(ListView),
          )
          .first;
      double remaining() =>
          t.widget<ListView>(list).controller!.position.extentAfter;
      expect(remaining(), lessThanOrEqualTo(2));
      await _tap(t, find.byTooltip('群成员'));
      expect(remaining(), lessThanOrEqualTo(2));
      await t.drag(list, const Offset(0, 980));
      await t.pumpAndSettle();
      expect(remaining(), greaterThan(50));
      final original = t.widget<ListView>(list).controller;
      for (final size in [const Size(390, 780), const Size(1240, 760)]) {
        t.view.physicalSize = size;
        await t.pumpAndSettle();
        expect(t.widget<ListView>(list).controller, same(original));
        expect(remaining(), greaterThan(50));
      }
      await _tap(t, find.byTooltip('关闭成员栏'));
      expect(remaining(), greaterThan(50));
      link.messages[_shared]!.add(_groupRow(15));
      link.unread[_shared] = 1;
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(link.confirmed, [14]);
      expect(t.takeException(), isNull);
      await _close(t);
    },
  );

  for (final size in [
    const Size(320, 640),
    const Size(568, 320),
    const Size(1200, 780),
  ]) {
    testWidgets(
      'group members recover the right Host and preserve the draft at $size',
      (t) async {
        final link = _groupAcrossHosts(guest: true);
        link.directory.devices.first
          ..online = false
          ..activity = DeviceActivity.ACTIVITY_SUSPENDING;
        await _start(t, link, size: size);
        await t.enterText(_input, '我的草稿');
        await _tap(t, find.byTooltip('群成员'));
        expect(_phase('remote/studio1b', '休眠'), findsOneWidget);
        expect(find.textContaining('仅在本机排队'), findsWidgets);
        expect(find.byTooltip('群组设置'), findsNothing);
        final scroll = find.descendant(
          of: find.byType(GroupMembers),
          matching: find.byType(Scrollable),
        );
        await t.scrollUntilVisible(
          _phase('one', '待同步'),
          90,
          scrollable: scroll,
        );
        expect(_phase('one', '待同步'), findsOneWidget);
        await t.scrollUntilVisible(
          _phase('remote/studio1b', '休眠'),
          -90,
          scrollable: scroll,
        );
        link.directory.devices.first
          ..online = true
          ..activity = DeviceActivity.ACTIVITY_IDLE;
        await t.pump(const Duration(seconds: 4));
        await t.pumpAndSettle();
        await t.scrollUntilVisible(
          _phase('remote/studio1b', '空闲'),
          -90,
          scrollable: scroll,
        );
        expect(_phase('remote/studio1b', '空闲'), findsOneWidget);
        expect(link.sent, isEmpty);
        if (size.width < 795) {
          await t.binding.handlePopRoute();
          await t.pumpAndSettle();
        } else {
          await _tap(t, find.byTooltip('关闭成员栏'));
        }
        expect(find.byType(GroupMembers), findsNothing);
        expect(t.widget<TextField>(_input).controller!.text, '我的草稿');
        expect(t.takeException(), isNull);
        await _close(t);
      },
    );
  }
}
