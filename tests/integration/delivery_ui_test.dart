// Run with tool/check_linux_hosts.sh --delivery-ui /path/to/onagents-host.
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/main.dart' show OnAgents;
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

import 'delivery_smoke.dart' show DirectHost, Phase, installFixture;
import 'hosts_smoke.dart' as hosts;
import 'hosts_ui_test.dart'
    show
        tap,
        visible,
        capture,
        env,
        frame,
        fonts,
        SignedInFixture,
        installTestAccount;

Future<void> desk(WidgetTester t, hosts.Node node) async {
  await t.pumpWidget(const SizedBox());
  await t.pumpAndSettle();
  await t.pumpWidget(
    RepaintBoundary(
      key: frame,
      child: OnAgents(
        key: ValueKey(node.name),
        auth: SignedInFixture(),
        transport: NativeTransport('', node.socket),
      ),
    ),
  );
  await visible(t, find.byKey(const ValueKey('collaboration')));
  if (node.hub.peers.length == 2 && node.name == 'B') {
    await visible(t, find.text('云杉').first);
    await capture('workspace-hosts');
  }
  await tap(t, find.byKey(const ValueKey('collaboration')));
  await visible(t, find.text('往来记录'));
}

Future<void> openForAll(WidgetTester t, hosts.Node node) async {
  await desk(t, node);
  await tap(t, find.text('选择开放'));
  await tap(t, find.byKey(ValueKey('publish-${node.hub.local.single.slot}')));
  await visible(t, find.text('停止开放'));
  await tap(t, find.byTooltip('关闭').last);
}

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;
  final binding = LiveTestWidgetsFlutterBinding();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;
  testWidgets(
    'open, send and decide over real participant QUIC streams',
    (t) async {
      hosts.binary = env['OA_TEST_HOST']!;
      hosts.root = env['OA_TEST_ROOT']!;
      final [a, b, c] = [
        for (final (i, ns) in env['OA_TEST_NAMESPACES']!.split(' ').indexed)
          hosts.Node(['A', 'B', 'C'][i], ns, allowProfile: true),
      ];
      final names = {a: '书房主机', b: '随身电脑', c: '客厅工作站'};
      final fixture = env['ONAGENTS_TEST_MODEL'];
      try {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        await fonts();
        await binding.setSurfaceSize(const Size(1320, 880));
        if (fixture != null) await installFixture(c, fixture);
        for (final n in names.keys) {
          await installTestAccount(n);
          await n.start();
          expect(
            await n.session.submit(
              Operation.RENAME_DEVICE,
              device: n.session.view!.device,
              text: names[n],
            ),
            isTrue,
          );
        }
        await hosts.associate(a, b);
        await hosts.associate(a, c);
        for (final n in names.keys) {
          await n.until(hosts.complete, 'admissions');
        }
        await a.profile('远山');
        // Register through the new journal. Its card must stay private
        // until explicitly selected in the existing collaboration desk.
        final chat = ConversationClient(b.session.transport, 'integration');
        await chat.request(
          ConversationCommand(
            action: ConversationAction.SAVE_AGENT,
            thread: 'agent/sparrow',
            agent: ChatAgent(
              id: 'sparrow',
              role: '观察员',
              style: 'auto',
              member: Member(name: '山雀', avatar: 1, instructions: '简短回答。'),
            ),
          ),
        );
        await b.refresh();
        expect(b.hub.local.single.address, isEmpty);
        await c.profile('云杉');
        await a.publish();
        await openForAll(t, b);
        await openForAll(t, c);
        for (final n in names.keys) {
          await n.until(
            (d) => d.collaboration.peers.length == 2,
            'two active addresses',
          );
        }
        final note = await a.sendTo(
          c.identity,
          '新的路线已确认，周五从湖畔出发。',
          work: false,
        );
        await a.reaches(note, Phase.DELIVERED);
        final ack = await c.sendTo(a.identity, '收到，我会整理沿途的观察记录。', work: false);
        await c.reaches(ack, Phase.DELIVERED);

        await desk(t, b);
        await tap(t, find.byTooltip('联系云杉'));
        await tap(t, find.text('请求处理'));
        const prompt = '给这段观察记录取一个简短的中文标题，只返回标题。清晨，两只斑鸠飞过平静的湖面。';
        await t.enterText(find.byKey(const ValueKey('direct-message')), prompt);
        await t.pumpAndSettle();
        await capture('direct-compose');
        await tap(t, find.text('发送请求'));
        await visible(t, find.text(prompt));
        await b.until((d) => d.collaboration.entries.isNotEmpty, 'send');
        final id = b.hub.entries.single.id;
        await c.reaches(id, Phase.AWAITING_APPROVAL);
        await desk(t, c);
        await visible(t, find.text('待确认'));
        await capture('direct-inbox');
        final tile = find.byKey(ValueKey('delivery-$id'));
        await tap(t, tile);
        await visible(t, find.text('协作请求'));
        await capture('direct-approval');
        if (fixture != null) {
          await tap(t, find.text('允许本机处理'));
          await c.reaches(id, Phase.PRIVATE_DRAFT, seconds: 140);
          await visible(t, find.text('待回传'));
          await tap(t, tile);
          await visible(t, find.text('本机草稿 · 仅你可见'));
          await capture('direct-review');
          await tap(t, find.text('确认回传'));
          await b.reaches(id, Phase.SHARED);
          await desk(t, b);
          await tap(t, tile);
          await visible(t, find.text('结果'));
          await capture('direct-result');
          await tap(t, find.byTooltip('关闭').last);
        } else {
          await tap(t, find.text('拒绝请求'));
          await b.reaches(id, Phase.REFUSED);
        }
        await binding.setSurfaceSize(const Size(390, 844));
        await t.pumpAndSettle();
        await capture('direct-narrow');
        await tap(t, tile);
        await visible(t, find.text('协作请求'));
        await tap(t, find.byTooltip('关闭').last);
        await tap(t, find.byTooltip('关闭').last);
        await tap(t, find.byTooltip('打开导航'));
        await tap(t, find.byKey(const ValueKey('devices')));
        await tap(t, find.text('进入跨设备协作'));
        await visible(t, find.text('往来记录'));
        expect(t.takeException(), isNull);
      } finally {
        await t.pumpWidget(const SizedBox());
        for (final n in names.keys) {
          if (n.child != null) await n.stop(crash: true);
        }
        await binding.setSurfaceSize(null);
        debugDefaultTargetPlatformOverride = null;
      }
    },
    skip: !env.containsKey('OA_TEST_NAMESPACES'),
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
