import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'local_test.dart' show MemoryLink, fixture, show, tap;

final owner = 'a' * 64;
final second = 'b' * 64;
final third = 'c' * 64;

LinkedHost peer(String id, {bool online = true}) => LinkedHost(
  hostId: id,
  name: '同名电脑',
  platform: 'Linux',
  online: online,
  modelReady: true,
);

class _Space extends MemoryLink {
  _Space(HostDirectory directory) : super(fixture(null)) {
    snapshot.device = DeviceProfile(
      id: 'local-workspace-id',
      name: '我的电脑',
      platform: 'Linux',
      architecture: 'x86_64',
    );
    snapshot.hosts = directory;
  }

  List<Command> get edits =>
      requests.where((r) => r.operation != Operation.SYNC).toList();

  @override
  Future<Reply> request(Command command) async {
    if (command.hasHosts() &&
        snapshot.hosts.change != command.hosts.expectedChange) {
      requests.add(command);
      return Reply(
        version: protocolVersion,
        snapshot: snapshot.deepCopy(),
        error: '设备关联状态已变化，请刷新后重试。',
      );
    }
    return super.request(command);
  }
}

Future<_Space> _open(WidgetTester t, HostDirectory directory, Size size) async {
  final link = _Space(directory);
  await show(t, link, size: size);
  await tap(
    t,
    size.width < 790
        ? find.byTooltip('我的设备')
        : find.byKey(const ValueKey('devices')),
  );
  expect(find.text('个人空间'), findsOneWidget);
  expect(find.text('进入跨设备协作'), findsNothing);
  expect(find.text('查看多设备示例'), findsNothing);
  expect(link.edits, isEmpty);
  return link;
}

void main() {
  testWidgets(
    'lost manager uses saved full fingerprint and separate confirmation',
    (t) async {
      final link = await _open(
        t,
        HostDirectory(
          change: 'old',
          managerId: owner,
          hostId: second,
          role: HostRole.PARTICIPANT,
          supportsManagerRetirement: true,
          peers: [peer(owner, online: false)],
        ),
        const Size(320, 660),
      );
      await tap(t, find.text('管理设备遗失'));
      expect(find.text(List.filled(16, 'AAAA').join(' ')), findsOneWidget);
      expect(link.edits, isEmpty);
      await tap(
        t,
        find.descendant(
          of: find.byType(Dialog).last,
          matching: find.byTooltip('关闭'),
        ),
      );
      expect(link.edits, isEmpty);
      await tap(t, find.text('管理设备遗失'));
      await tap(t, find.text('停用旧配对'));
      final command = link.edits.single;
      expect(command.hosts.action, HostAction.RETIRE_LOST_MANAGER);
      expect(command.hosts.hostId, owner);
      expect(command.hosts.expectedChange, 'old');
      expect(command.paths, isEmpty);
      expect(command.text, isEmpty);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'manager selects one paired recovery member by full fingerprint',
    (t) async {
      final link = await _open(
        t,
        HostDirectory(
          change: 'recovery-set',
          hostId: owner,
          managerId: owner,
          role: HostRole.MANAGER,
          supportsManagerRecovery: true,
          peers: [peer(second, online: false), peer(third)],
        ),
        const Size(320, 660),
      );

      await tap(t, find.text('接任管理设置'));
      await tap(t, find.text('指定接任者'));
      expect(find.text(List.filled(16, 'BBBB').join(' ')), findsOneWidget);
      expect(
        find.textContaining(List.filled(16, 'CCCC').join(' ')),
        findsOneWidget,
      );
      final onlineOption = find.byKey(ValueKey('recovery-$third'));
      final offlineOption = find.byKey(ValueKey('recovery-$second'));
      expect(onlineOption, findsOneWidget);
      expect(offlineOption, findsOneWidget);
      expect(
        t.getTopLeft(onlineOption).dy,
        lessThan(t.getTopLeft(offlineOption).dy),
      );
      expect(
        find.descendant(
          of: find.byType(Dialog).last,
          matching: find.text('同名电脑'),
        ),
        findsNWidgets(2),
      );
      await tap(t, find.byKey(ValueKey('select-recovery-$third')));
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, '核对并指定'))
            .onPressed,
        isNotNull,
      );
      await tap(t, find.text('核对并指定'));
      expect(find.text('核对接任设备'), findsOneWidget);
      expect(
        find.textContaining(List.filled(16, 'CCCC').join(' ')),
        findsOneWidget,
      );
      await tap(t, find.text('确认指定'));

      final command = link.edits.single;
      expect(command.hosts.action, HostAction.SET_RECOVERY_MANAGER);
      expect(command.hosts.hostId, third);
      expect(command.hosts.expectedChange, 'recovery-set');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('manager clears only the exact current recovery designation', (
    t,
  ) async {
    final link = await _open(
      t,
      HostDirectory(
        change: 'recovery-clear',
        hostId: owner,
        managerId: owner,
        role: HostRole.MANAGER,
        supportsManagerRecovery: true,
        recoveryManagerId: second,
        peers: [peer(second, online: false)],
      ),
      const Size(750, 360),
    );

    await tap(t, find.text('接任管理设置'));
    expect(find.text('已指定 · 同名电脑 · 离线'), findsOneWidget);
    expect(find.text(List.filled(16, 'BBBB').join(' ')), findsOneWidget);
    expect(find.text('指定接任者'), findsNothing);
    await tap(t, find.text('撤销接任指定'));
    expect(find.text('撤销接任指定？'), findsOneWidget);
    expect(find.text(List.filled(16, 'BBBB').join(' ')), findsOneWidget);
    await tap(t, find.text('撤销指定'));

    final command = link.edits.single;
    expect(command.hosts.action, HostAction.CLEAR_RECOVERY_MANAGER);
    expect(command.hosts.hostId, second);
    expect(command.hosts.expectedChange, 'recovery-clear');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('only a paused designated participant can recover management', (
    t,
  ) async {
    final link = await _open(
      t,
      HostDirectory(
        change: 'recovery-run',
        hostId: second,
        managerId: owner,
        role: HostRole.PARTICIPANT,
        paused: true,
        supportsManagerRecovery: true,
        supportsManagerRetirement: true,
        recoveryManagerId: second,
        peers: [peer(owner, online: false)],
      ),
      const Size(320, 660),
    );

    expect(find.text('管理设备遗失'), findsNothing);
    expect(find.text('接任空间管理'), findsOneWidget);
    await tap(t, find.text('接任空间管理'));
    expect(find.text(List.filled(16, 'AAAA').join(' ')), findsOneWidget);
    expect(find.text(List.filled(16, 'BBBB').join(' ')), findsOneWidget);
    expect(find.textContaining('保留原空间编号'), findsOneWidget);
    expect(find.textContaining('停用旧管理员证书'), findsOneWidget);
    expect(find.textContaining('不会自动继承历史记录或成员'), findsOneWidget);
    expect(find.textContaining('保持暂停'), findsOneWidget);
    expect(find.textContaining('离线设备不会'), findsOneWidget);
    await tap(
      t,
      find.descendant(
        of: find.byType(Dialog).last,
        matching: find.byTooltip('关闭'),
      ),
    );
    expect(link.edits, isEmpty);

    await tap(t, find.text('接任空间管理'));
    await tap(t, find.text('确认接任并停用旧管理员'));
    final command = link.edits.single;
    expect(command.hosts.action, HostAction.RECOVER_MANAGEMENT);
    expect(command.hosts.hostId, owner);
    expect(command.hosts.expectedChange, 'recovery-run');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('recovery confirmation retains displayed change token', (
    t,
  ) async {
    final link = await _open(
      t,
      HostDirectory(
        change: 'recovery-before-dialog',
        hostId: second,
        managerId: owner,
        role: HostRole.PARTICIPANT,
        paused: true,
        supportsManagerRecovery: true,
        recoveryManagerId: second,
        peers: [peer(owner)],
      ),
      const Size(1240, 860),
    );
    await tap(t, find.text('接任空间管理'));

    link.snapshot.hosts.change = 'recovery-after-dialog';
    await tap(t, find.text('确认接任并停用旧管理员'));

    final command = link.edits.single;
    expect(command.hosts.action, HostAction.RECOVER_MANAGEMENT);
    expect(command.hosts.hostId, owner);
    expect(command.hosts.expectedChange, 'recovery-before-dialog');
    expect(find.textContaining('设备关联状态已变化'), findsWidgets);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('recovery controls require capability and manager availability', (
    t,
  ) async {
    final legacy = await _open(
      t,
      HostDirectory(
        change: 'legacy',
        hostId: owner,
        managerId: owner,
        role: HostRole.MANAGER,
        peers: [peer(second)],
      ),
      const Size(1240, 860),
    );
    expect(find.text('指定接任者'), findsNothing);
    expect(find.text('更换接任者'), findsNothing);
    await t.pumpWidget(const SizedBox());
    expect(legacy.edits, isEmpty);

    final pending = await _open(
      t,
      HostDirectory(
        change: 'pending',
        hostId: owner,
        managerId: owner,
        role: HostRole.MANAGER,
        supportsManagerRecovery: true,
        pending: peer(third),
        peers: [peer(second)],
      ),
      const Size(1240, 860),
    );
    await tap(t, find.text('接任管理设置'));
    expect(
      t.widget<TextButton>(find.widgetWithText(TextButton, '指定接任者')).onPressed,
      isNull,
    );
    await t.pumpWidget(const SizedBox());
    expect(pending.edits, isEmpty);
  });

  final blockedManagerStates = <(String, HostDirectory)>[
    (
      'paused',
      HostDirectory(
        change: 'paused-manager',
        hostId: owner,
        managerId: owner,
        role: HostRole.MANAGER,
        paused: true,
        supportsManagerRecovery: true,
        peers: [peer(second)],
      ),
    ),
    (
      'inviting',
      HostDirectory(
        change: 'inviting-manager',
        hostId: owner,
        managerId: owner,
        role: HostRole.MANAGER,
        invitation: 'oa-space-1.waiting',
        secondsLeft: 30,
        supportsManagerRecovery: true,
        peers: [peer(second)],
      ),
    ),
  ];
  for (final (state, directory) in blockedManagerStates) {
    testWidgets('manager cannot designate while $state', (t) async {
      final link = await _open(t, directory, const Size(1240, 860));
      await tap(t, find.text('接任管理设置'));
      expect(
        t
            .widget<TextButton>(find.widgetWithText(TextButton, '指定接任者'))
            .onPressed,
        isNull,
      );
      expect(link.edits, isEmpty);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('designated participant must pause before recovery appears', (
    t,
  ) async {
    final link = await _open(
      t,
      HostDirectory(
        change: 'not-paused',
        hostId: second,
        managerId: owner,
        role: HostRole.PARTICIPANT,
        supportsManagerRecovery: true,
        recoveryManagerId: second,
        peers: [peer(owner)],
      ),
      const Size(365, 625),
    );
    expect(find.text('接任空间管理'), findsNothing);
    expect(find.text('管理设备遗失'), findsNothing);
    expect(link.edits, isEmpty);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  for (final blocked in [
    HostDirectory(
      change: 'paused-manager',
      hostId: owner,
      managerId: owner,
      role: HostRole.MANAGER,
      paused: true,
      supportsManagerRecovery: true,
      peers: [peer(second)],
    ),
    HostDirectory(
      change: 'inviting-manager',
      hostId: owner,
      managerId: owner,
      role: HostRole.MANAGER,
      invitation: 'oa-space-1.waiting',
      secondsLeft: 30,
      supportsManagerRecovery: true,
      peers: [peer(second)],
    ),
  ]) {
    testWidgets('manager cannot designate while paused or inviting', (t) async {
      final link = await _open(t, blocked, const Size(1240, 860));
      await tap(t, find.text('接任管理设置'));
      expect(
        t
            .widget<TextButton>(find.widgetWithText(TextButton, '指定接任者'))
            .onPressed,
        isNull,
      );
      expect(link.edits, isEmpty);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'a nominee can inspect the synchronized pin before pausing and decline explicitly',
    (t) async {
      final link = await _open(
        t,
        HostDirectory(
          change: 'nominee-declines',
          hostId: second,
          managerId: owner,
          role: HostRole.PARTICIPANT,
          supportsManagerRecovery: true,
          supportsManagerRetirement: true,
          recoveryManagerId: second,
          peers: [peer(owner, online: false)],
        ),
        const Size(320, 660),
      );
      expect(find.text('接任空间管理'), findsNothing);
      expect(find.text('放弃接任并停用旧配对'), findsNothing);
      await tap(t, find.text('本机已被指定为接任设备'));
      expect(find.text(List.filled(16, 'BBBB').join(' ')), findsOneWidget);
      await tap(t, find.text('放弃接任并停用旧配对'));
      expect(find.textContaining('无法再用本机恢复原空间编号'), findsOneWidget);
      expect(link.edits, isEmpty);
      await tap(t, find.text('停用旧配对'));
      final command = link.edits.single.hosts;
      expect(command.action, HostAction.RETIRE_LOST_MANAGER);
      expect(command.hostId, owner);
      expect(command.expectedChange, 'nominee-declines');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('undesignated member keeps lost-manager retirement', (t) async {
    final link = await _open(
      t,
      HostDirectory(
        change: 'not-designated',
        hostId: second,
        managerId: owner,
        role: HostRole.PARTICIPANT,
        supportsManagerRecovery: true,
        supportsManagerRetirement: true,
        recoveryManagerId: third,
        peers: [peer(owner, online: false), peer(third, online: false)],
      ),
      const Size(365, 625),
    );

    expect(find.text('接任空间管理'), findsNothing);
    await tap(t, find.text('接任设备 · 同名电脑'));
    expect(find.text(List.filled(16, 'CCCC').join(' ')), findsWidgets);
    expect(find.text('放弃接任并停用旧配对'), findsNothing);
    expect(find.text('管理设备遗失'), findsOneWidget);
    expect(t.takeException(), isNull);
    expect(link.edits, isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'replacement requires complete old pin even with an open invitation',
    (t) async {
      final link = await _open(
        t,
        HostDirectory(
          change: 'empty-manager',
          managerId: second,
          hostId: second,
          role: HostRole.MANAGER,
          supportsManagerRetirement: true,
          secondsLeft: 100,
          invitation: 'oa-space-1.pending',
        ),
        const Size(1240, 860),
      );
      await tap(t, find.text('管理设备遗失'));
      final field = find.byType(TextField).last;
      await t.enterText(field, owner.substring(0, 16));
      await t.pump();
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, '核对旧配对'))
            .onPressed,
        isNull,
      );
      await t.enterText(field, List.filled(16, 'AAAA').join(' '));
      await t.pump();
      await tap(t, find.text('核对旧配对'));
      expect(link.edits, isEmpty);
      await tap(t, find.text('停用旧配对'));
      expect(link.edits.single.hosts.hostId, owner);
      expect(link.edits.single.hosts.action, HostAction.RETIRE_LOST_MANAGER);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'rejoining binds the separately verified new manager fingerprint',
    (t) async {
      final link = await _open(
        t,
        HostDirectory(
          change: 'retired',
          hostId: second,
          role: HostRole.STANDALONE,
          requiresManualPairing: true,
          supportsManagerRetirement: true,
        ),
        const Size(1240, 860),
      );
      await tap(t, find.text('加入空间'));
      await t.enterText(find.byType(TextField).last, 'oa-space-1.new');
      await t.pump();
      await tap(t, find.text('申请加入'));
      expect(find.text('核对新管理设备'), findsOneWidget);
      expect(link.edits, isEmpty);
      await t.enterText(
        find.byType(TextField).last,
        List.filled(16, 'CCCC').join(' '),
      );
      await t.pump();
      await tap(t, find.text('指纹已核对，申请加入'));
      final command = link.edits.single;
      expect(command.hosts.invitation, 'oa-space-1.new');
      expect(command.hosts.hostId, third);
      expect(command.hosts.action, HostAction.JOIN_SPACE);
      expect(command.text, isEmpty);
      expect(command.paths, isEmpty);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final size in const [Size(1240, 860), Size(320, 660), Size(750, 360)]) {
    testWidgets('duplicate names stay distinct on the real directory $size', (
      t,
    ) async {
      final link = await _open(
        t,
        HostDirectory(
          change: 'one',
          role: HostRole.MANAGER,
          hostId: owner,
          managerId: owner,
          peers: [peer(second), peer(third, online: false)],
        ),
        size,
      );
      expect(find.text('管理设备遗失'), findsNothing);
      expect(find.text('2 / 3 台在线'), findsOneWidget);
      expect(find.text('同名电脑'), findsNWidgets(2));
      expect(find.text('模型就绪'), findsOneWidget);
      expect(find.text('离线'), findsOneWidget);
      expect(find.text('未配对'), findsNothing);
      await tap(
        t,
        find.descendant(
          of: find.byKey(ValueKey(third)),
          matching: find.byTooltip('移除设备'),
        ),
      );
      expect(find.textContaining('CCCC CCCC CCCC CCCC'), findsNWidgets(2));
      expect(link.edits, isEmpty);
      link.snapshot.hosts.change = 'new-membership';
      await t.pump(const Duration(seconds: 5));
      await tap(t, find.text('确认移除'));
      final command = link.edits.single;
      expect(command.operation, Operation.MANAGE_HOSTS);
      expect(command.hosts.action, HostAction.REVOKE_HOST);
      expect(command.hosts.hostId, third);
      expect(command.hosts.expectedChange, 'one');
      expect(command.hosts.invitation, isEmpty);
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.textContaining('设备关联状态已变化'),
        ),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets(
      'pending proof names both fingerprints and targets one Host $size',
      (t) async {
        final link = await _open(
          t,
          HostDirectory(
            change: 'proof',
            hostId: owner,
            managerId: owner,
            role: HostRole.MANAGER,
            pending: peer(second),
            secondsLeft: 119,
          ),
          size,
        );
        expect(find.text('AAAA AAAA AAAA AAAA'), findsOneWidget);
        expect(find.text('BBBB BBBB BBBB BBBB'), findsOneWidget);
        expect(find.text('复制邀请'), findsNothing);
        await tap(t, find.text('指纹一致，允许加入'));
        final command = link.edits.single;
        expect(command.hosts.hostId, second);
        expect(command.hosts.action, HostAction.CONFIRM_HOST);
        expect(command.hosts.expectedChange, 'proof');
        expect(command.deviceId, isEmpty);
        expect(command.text, isEmpty);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'join input is explicit, transient and kept out of prompts $size',
      (t) async {
        final link = await _open(
          t,
          HostDirectory(
            change: 'first',
            hostId: second,
            role: HostRole.STANDALONE,
          ),
          size,
        );
        await tap(t, find.text('加入空间'));
        expect(link.edits, isEmpty);
        final entry = find.byType(TextField).last;
        expect(t.widget<TextField>(entry).obscureText, isTrue);
        await t.enterText(entry, '  oa-space-1.example  ');
        await t.pump();
        await tap(t, find.text('申请加入'));
        final command = link.edits.single;
        expect(command.hosts.action, HostAction.JOIN_SPACE);
        expect(command.hosts.invitation, 'oa-space-1.example');
        expect(command.text, isEmpty);
        expect(command.paths, isEmpty);
        expect(command.hasUiEvent(), isFalse);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('unavailable trust data leaves local controls independent', (
    t,
  ) async {
    final link = await _open(
      t,
      HostDirectory(notice: '无法读取设备信任记录。'),
      const Size(375, 668),
    );
    expect(find.text('邀请设备'), findsNothing);
    expect(find.text('加入空间'), findsNothing);
    expect(find.textContaining('本机工作区仍可使用'), findsOneWidget);
    expect(find.textContaining('无法读取设备信任记录'), findsOneWidget);
    expect(find.byTooltip('修改设备名称'), findsOneWidget);
    expect(link.edits, isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  for (final entry in {
    HostLinkIssue.LINK_IDENTITY: '设备身份未通过验证',
    HostLinkIssue.LINK_PUNCH_TIMEOUT: '跨网络直连超时',
    HostLinkIssue.LINK_UDP_DENIED: '本机不允许 UDP 连接',
    HostLinkIssue.LINK_OFFLINE: '管理设备已离线',
    HostLinkIssue.LINK_SLEEPING: '管理设备正在休眠',
    HostLinkIssue.LINK_TIMEOUT: '管理设备未响应',
    HostLinkIssue.LINK_NO_ROUTE: '本机没有可用的局域网地址',
  }.entries) {
    testWidgets(
      'specific direct link advice and a scoped retry ${entry.key.name}',
      (t) async {
        final link = await _open(
          t,
          HostDirectory(
            change: 'old-route',
            hostId: second,
            managerId: owner,
            role: HostRole.PARTICIPANT,
            managerAddress: '192.168.1.1',
            notice: 'generic message',
            linkIssue: entry.key,
            supportsLinkRetry: true,
            peers: [peer(owner, online: false)],
          ),
          entry.key == HostLinkIssue.LINK_IDENTITY
              ? const Size(1240, 860)
              : const Size(320, 640),
        );
        expect(find.text(entry.value), findsOneWidget);
        expect(find.text('generic message'), findsNothing);
        if (entry.key == HostLinkIssue.LINK_TIMEOUT) {
          expect(find.textContaining('防火墙'), findsNothing);
          expect(find.textContaining('UDP'), findsNothing);
        }
        await tap(t, find.text('重试连接'));
        final request = link.edits.single;
        expect(request.operation, Operation.MANAGE_HOSTS);
        expect(request.hosts.action, HostAction.RETRY_LINK);
        expect(request.hosts.expectedChange, 'old-route');
        expect(request.hosts.invitation, isEmpty);
        expect(request.hosts.address, isEmpty);
        expect(request.hosts.hasCollaboration(), isFalse);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('route repair can never become a new space invitation', (
    t,
  ) async {
    final link = await _open(
      t,
      HostDirectory(
        change: 'former-address',
        hostId: second,
        managerId: owner,
        role: HostRole.PARTICIPANT,
        managerAddress: '192.168.1.1',
        peers: [peer(owner, online: false), peer(third, online: false)],
      ),
      const Size(365, 625),
    );
    expect(find.text('管理设备未连接'), findsOneWidget);
    expect(find.text('重试连接'), findsNothing);
    expect(find.text('未同步'), findsOneWidget);
    expect(find.text('模型就绪'), findsNothing);
    expect(find.textContaining('192.168.1.1'), findsOneWidget);
    await tap(t, find.text('更新地址'));
    await t.enterText(find.byType(TextField).last, '192.168.1.2');
    await t.pump();
    await tap(t, find.text('确认更新'));
    final command = link.edits.single;
    expect(command.hosts.action, HostAction.UPDATE_ROUTE);
    expect(command.hosts.address, '192.168.1.2');
    expect(command.hosts.invitation, isEmpty);
    expect(command.hosts.hostId, isEmpty);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('invitation is copied only on demand and never displayed', (
    t,
  ) async {
    const secret = 'oa-space-1.copy-only';
    final writes = <String>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        writes.add((call.arguments as Map)['text'] as String);
      }
      if (call.method == 'Clipboard.getData') fail('silent clipboard access');
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final link = await _open(
      t,
      HostDirectory(
        change: 'invite',
        hostId: owner,
        managerId: owner,
        role: HostRole.MANAGER,
        invitation: secret,
        secondsLeft: 91,
      ),
      const Size(1200, 880),
    );
    expect(find.textContaining(secret), findsNothing);
    expect(writes, isEmpty);
    await tap(t, find.text('复制邀请'));
    expect(writes, [secret]);
    await tap(t, find.text('取消邀请'));
    expect(link.edits.single.hosts.action, HostAction.CANCEL_PAIRING);
    expect(link.edits.single.hosts.invitation, isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('participants cannot manage peers or report cached readiness', (
    t,
  ) async {
    final link = await _open(
      t,
      HostDirectory(
        change: 'idle',
        hostId: second,
        managerId: owner,
        role: HostRole.PARTICIPANT,
        paused: true,
        supportsLinkRetry: true,
        linkIssue: HostLinkIssue.LINK_PUNCH_TIMEOUT,
        peers: [peer(owner), peer(third)],
      ),
      const Size(360, 610),
    );
    expect(find.text('未同步'), findsNWidgets(2));
    expect(find.text('跨网络直连超时'), findsNothing);
    expect(find.text('重试连接'), findsNothing);
    expect(find.text('管理设备'), findsOneWidget);
    expect(find.text('模型就绪'), findsNothing);
    expect(find.byTooltip('移除设备'), findsNothing);
    expect(find.text('邀请设备'), findsNothing);
    await tap(t, find.text('恢复连接'));
    expect(link.edits.single.hosts.action, HostAction.RESUME_LINKS);
    await t.pumpWidget(const SizedBox());
  });
}
