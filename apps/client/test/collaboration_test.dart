import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/collaboration/desk.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';
import 'local_test.dart' show MemoryLink, fixture, show, tap;

final me = '1' * 64;
final other = '2' * 64;
final same = '3' * 64;
final local = 'a' * 64;
final target = 'b' * 64;
final alternate = 'c' * 64;

class _Peer extends MemoryLink {
  _Peer() : super(fixture(null)) {
    snapshot.device = DeviceProfile(
      name: '我的电脑',
      platform: 'Linux',
      architecture: 'x86_64',
    );
    snapshot.hosts = HostDirectory(
      hostId: me,
      managerId: other,
      role: HostRole.PARTICIPANT,
      change: 'first',
      spaceId: 'd' * 32,
      peers: [
        for (final id in [other, same])
          LinkedHost(
            name: '同名工作站',
            hostId: id,
            online: true,
            modelReady: true,
            platform: 'Linux',
          ),
      ],
      collaboration: Collaboration(
        connected: true,
        local: [
          AgentCard(name: '本机成员', address: local, hostId: me, slot: 'primary'),
          AgentCard(
            name: '另一个成员',
            group: '组一',
            slot: '1/editor',
            address: 'e' * 64,
            hostId: me,
          ),
        ],
        peers: [
          for (final p in [(other, target), (same, alternate)])
            AgentCard(name: '同名智能体', address: p.$2, hostId: p.$1),
        ],
        entries: [
          Delivery(
            id: 'task',
            revision: 4,
            work: true,
            peerId: other,
            peerAddress: target,
            localAddress: local,
            localAgent: '本机成员',
            peerAgent: '同名智能体',
            peerName: '同名工作站',
            phase: DeliveryPhase.AWAITING_APPROVAL,
            reachable: true,
            preview: '一段要审核的请求文本',
            createdAt: 1700000000,
            expiresAt: 1700086400,
          ),
        ],
      ),
    );
  }
  @override
  Future<Reply> request(Command cmd) async {
    final reply = await super.request(cmd);
    if (cmd.hosts.collaboration.action == CollaborationAction.READ_DELIVERY) {
      reply.snapshot.hosts.collaboration.detail = DeliveryDetail(
        delivery: snapshot.hosts.collaboration.entries.single.deepCopy(),
        text: '一段要审核的请求文本',
        result:
            snapshot.hosts.collaboration.entries.single.phase ==
                DeliveryPhase.PRIVATE_DRAFT
            ? '待核对的草稿'
            : null,
      );
    }
    return reply;
  }
}

class _DeskFixture extends StatefulWidget {
  const _DeskFixture(this.port);

  final _Peer port;

  @override
  State<_DeskFixture> createState() => _DeskFixtureState();
}

class _DeskFixtureState extends State<_DeskFixture> {
  late final session = LocalSession(widget.port)..connect();

  @override
  void dispose() {
    session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: StreamBuilder<void>(
      stream: session.changes,
      builder: (context, _) => session.view == null
          ? const SizedBox.shrink()
          : CollaborationDesk(session, create: () {}),
    ),
  );
}

Future<_Peer> _openDesk(WidgetTester t, Size size) async {
  final port = _Peer();
  // Exercise delivery and approval widgets in isolation. The workspace no
  // longer has a separate navigation destination for same-account sessions.
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(theme: buildTheme(), home: _DeskFixture(port)),
  );
  await t.pumpAndSettle();
  expect(find.text('往来记录'), findsOneWidget);
  return port;
}

void main() {
  testWidgets('a full directory stays searchable by name and address', (
    t,
  ) async {
    final port = await _openDesk(t, const Size(390, 824));
    final peers = port.snapshot.hosts.collaboration.peers;
    for (var i = 0; i < 14; i++) {
      final host = (i + 30).toRadixString(16).padLeft(64, '0');
      port.snapshot.hosts.peers.add(
        LinkedHost(
          hostId: host,
          name: '我的设备 $i',
          online: true,
          platform: 'Linux',
        ),
      );
      for (var j = 0; j < 4; j++) {
        peers.add(
          AgentCard(
            hostId: host,
            name: '远方$i-$j',
            address: '${i * 4 + j}'.padLeft(64, '0'),
          ),
        );
      }
    }
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    await tap(t, find.byKey(const ValueKey('direct-directory')));
    await t.enterText(find.byType(TextField).last, '远方13-3');
    await t.pumpAndSettle();
    expect(find.text('远方13-2'), findsNothing);
    await tap(t, find.byKey(ValueKey('choose-${peers.last.address}')));
    expect(find.text('发起协作'), findsOneWidget);
    expect(find.text('远方13-3'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final size in const [
    Size(1320, 840),
    Size(320, 660),
    Size(740, 340),
    Size(800, 740),
    Size(1080, 700),
  ]) {
    testWidgets('duplicate names and correct address on $size', (t) async {
      final port = await _openDesk(t, size);
      expect(find.text('同名智能体'), findsNWidgets(2));
      await tap(t, find.byKey(ValueKey('contact-$alternate')));
      expect(find.textContaining('3333 3333 3333 3333'), findsOneWidget);
      await tap(t, find.text('请求处理'));
      final field = find.byKey(const ValueKey('direct-message'));
      await t.enterText(field, '给第二位成员的内容。');
      await t.pumpAndSettle();
      await tap(t, find.text('发送请求'));
      expect(t.takeException(), isNull);
      final cmd = port.requests.lastWhere((c) => c.hasHosts());
      expect(cmd.hosts.collaboration.target, alternate);
      expect(cmd.hosts.collaboration.origin, local);
      expect(cmd.hosts.collaboration.text, '给第二位成员的内容。');
      expect(cmd.hasMember(), isFalse);
      expect(cmd.text, isEmpty);
      expect(cmd.hosts.collaboration.action, CollaborationAction.REQUEST_WORK);
    });
  }

  testWidgets('a dialog cannot approve a revised or cancelled request', (
    t,
  ) async {
    final port = await _openDesk(t, const Size(1280, 820));
    await tap(t, find.byKey(const ValueKey('delivery-task')));
    expect(find.text('允许本机处理'), findsOneWidget);
    port.snapshot.hosts.collaboration.entries.single
      ..revision = 5
      ..phase = DeliveryPhase.WITHDRAWN;
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    expect(find.textContaining('状态有变化'), findsOneWidget);
    expect(
      t
          .widget<FilledButton>(
            find.ancestor(
              of: find.text('允许本机处理'),
              matching: find.bySubtype<FilledButton>(),
            ),
          )
          .onPressed,
      isNull,
    );
    await tap(t, find.text('允许本机处理'));
    expect(
      port.requests.where(
        (c) => c.hosts.collaboration.action == CollaborationAction.ALLOW_RUN,
      ),
      isEmpty,
    );
  });

  testWidgets('private drafts never bypass a distinct share action', (t) async {
    final port = await _openDesk(t, const Size(360, 740));
    port.snapshot.hosts.collaboration.entries.single
      ..revision = 7
      ..phase = DeliveryPhase.PRIVATE_DRAFT;
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    await tap(t, find.byKey(const ValueKey('delivery-task')));
    expect(
      port.requests.last.hosts.collaboration.action,
      CollaborationAction.READ_DELIVERY,
    );
    expect(find.text('允许本机处理'), findsNothing);
    expect(find.text('确认回传'), findsOneWidget);
    await tap(t, find.text('确认回传'));
    final decision = port.requests.last.hosts.collaboration;
    expect(decision.action, CollaborationAction.SHARE_RESULT);
    expect(decision.id, 'task');
    expect(decision.revision, 7);
  });

  testWidgets('a reply keeps the original pair of addresses and is a note', (
    t,
  ) async {
    final port = await _openDesk(t, const Size(390, 844));
    final sender = port.snapshot.hosts.collaboration.local.last;
    port.snapshot.hosts.collaboration.entries.single
      ..work = false
      ..localAddress = sender.address
      ..localAgent = sender.name
      ..phase = DeliveryPhase.DELIVERED;
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    await tap(t, find.byKey(const ValueKey('delivery-task')));
    await tap(t, find.text('给对方发消息'));
    await t.enterText(find.byKey(const ValueKey('direct-message')), '收到。');
    await t.pumpAndSettle();
    await tap(t, find.text('发送消息'));
    final reply = port.requests
        .lastWhere((c) => c.hasHosts())
        .hosts
        .collaboration;
    expect(reply.action, CollaborationAction.SEND_NOTE);
    expect(reply.origin, sender.address);
    expect(reply.target, target);
    expect(reply.text, '收到。');
    expect(t.takeException(), isNull);
  });

  testWidgets('same-account access has no separate navigation destination', (
    t,
  ) async {
    await show(t, _Peer());
    expect(find.byKey(const ValueKey('collaboration')), findsNothing);
    for (final title in ['跨设备会话', '跨设备协作', '任务与记录']) {
      expect(find.text(title), findsNothing);
    }
  });

  testWidgets('a presence-only Host does not advertise direct actions', (
    t,
  ) async {
    final port = _Peer()..snapshot.hosts.clearCollaboration();
    await show(t, port);
    expect(find.byKey(const ValueKey('collaboration')), findsNothing);
  });
}
