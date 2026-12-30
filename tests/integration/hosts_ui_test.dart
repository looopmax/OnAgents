// Run with tool/check_linux_hosts.sh --client /path/to/onagents-host.
// The Flutter test engine uses real time, the production page, SDK and IPC.
// Clipboard and GitHub identity are test doubles. Each journal is real.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/main.dart' show OnAgents;
import 'package:onagents/workspace/sidebar.dart' show WorkspaceSidebar;
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';
import 'package:onagents_platform/onagents_platform.dart';

import 'hosts_smoke.dart' as hosts;

// These tests use isolated temporary Host roots, never a cloud account.
class SignedInFixture extends Fake implements GitHubAuth {
  SignedInFixture([String owner = 'integration', String displayName = '本地测试'])
    : account = GitHubAccount(owner, displayName, 'integration');

  @override
  final GitHubAccount account;
  @override
  Stream<AuthProblem> get invalidations => const Stream.empty();
  @override
  Future<bool> restore() async => true;
  @override
  void resume() {}
  @override
  void dispose() {}
}

final env = Platform.environment;
final frame = GlobalKey();

Future<void> renameFixtureDevice(ConversationClient client, String name) async {
  final reply = await client.transport.request(
    Command(version: protocolVersion, operation: Operation.SYNC),
  );
  final profile = reply.snapshot.device;
  final renamed = await client.transport.request(
    Command(
      version: protocolVersion,
      operation: Operation.RENAME_DEVICE,
      deviceId: profile.id,
      revision: profile.revision,
      text: name,
      commandId: client.newId(),
    ),
  );
  expect(renamed.error, isEmpty);
}

Future<void> installTestAccount(hosts.Node node) async {
  final root = Directory('${node.home}/.local/share/onagents');
  await root.create(recursive: true);
  final account = File('${root.path}/supabase-account.json');
  await account.writeAsString(
    jsonEncode({
      'provider': 'github',
      'user_id': 'integration',
      'supabase_url': 'http://127.0.0.1:9',
      'anon_key': 'sb_publishable_local_fixture',
      'access_token': 'test-access',
      'refresh_token': 'test-refresh',
      'expires_at': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
    }),
  );
  expect((await Process.run('chmod', ['700', root.path])).exitCode, 0);
  expect((await Process.run('chmod', ['600', account.path])).exitCode, 0);
}

Future<void> fonts() async {
  // Optional evidence on machines with CJK fonts. The tests need no fonts.
  for (final (family, path) in [
    ('Roboto', env['OA_TEST_FONT']),
    if (Platform.isMacOS) ...[
      ('.AppleSystemUIFont', env['OA_TEST_FONT']),
      ('PingFang SC', env['OA_TEST_FONT']),
    ],
    ('Noto Sans CJK SC', env['OA_TEST_FONT']),
    ('monospace', env['OA_TEST_MONO']),
    ('MaterialIcons', env['OA_TEST_MATERIAL_ICONS']),
    ('packages/lucide_icons/Lucide', env['OA_TEST_ICONS']),
  ]) {
    if (path != null) {
      final loader = FontLoader(family)
        ..addFont(File(path).readAsBytes().then(ByteData.sublistView));
      await loader.load();
    }
  }
}

Future<void> capture(String name) async {
  final dir = env['OA_TEST_PICTURES'];
  if (dir == null) return;
  final boundary =
      frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: 1.25);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  await File('$dir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  image.dispose();
}

Future<void> visible(WidgetTester t, Finder finder) async {
  final watch = Stopwatch()..start();
  while (finder.evaluate().isEmpty) {
    if (watch.elapsed > const Duration(seconds: 14)) {
      fail('Timed out waiting for $finder');
    }
    await t.pump(const Duration(milliseconds: 100));
  }
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, Finder finder) async {
  await visible(t, finder);
  await t.ensureVisible(finder.first);
  await t.tap(finder.first);
  await t.pumpAndSettle();
}

Future<void> open(WidgetTester t, hosts.Node n) async {
  // Close any current window first, including its Navigator and modal routes.
  // Reopening the same Host must not inherit the previous devices dialog.
  await t.pumpWidget(const SizedBox.shrink());
  await t.pumpAndSettle();
  await t.pumpWidget(
    RepaintBoundary(
      key: frame,
      child: OnAgents(
        key: ValueKey(n.name),
        auth: SignedInFixture(),
        transport: NativeTransport('', n.socket),
      ),
    ),
  );
  await tap(t, find.byKey(const ValueKey('devices')));
  await visible(t, find.text('个人空间'));
  expect(find.text('查看多设备示例'), findsNothing);
}

String fingerprint(hosts.Node n) => RegExp(
  r'.{4}',
).allMatches(n.identity.toUpperCase()).take(4).map((m) => m.group(0)).join(' ');

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;
  final binding = LiveTestWidgetsFlutterBinding();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;
  testWidgets(
    'three real Hosts are associated through the production Flutter UI',
    (t) async {
      hosts.binary = env['OA_TEST_HOST']!;
      hosts.root = env['OA_TEST_ROOT']!;
      final [one, two, three] = env['OA_TEST_NAMESPACES']!.split(' ');
      final a = hosts.Node('A', one),
          b = hosts.Node('B', two),
          c = hosts.Node('C', three);
      final other = hosts.Node('unrelated', one);
      final names = {a: '书房主机', b: '随身电脑', c: '客厅工作站'};
      String? copied;
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (
        method,
      ) async {
        if (method.method == 'Clipboard.setData') {
          copied = (method.arguments as Map)['text'] as String;
        }
        if (method.method == 'Clipboard.getData') fail('implicit read');
        return null;
      });
      try {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        await fonts();
        await binding.setSurfaceSize(const Size(1320, 1000));
        for (final n in names.keys) {
          await installTestAccount(n);
          await n.start();
          expect(
            await n.session.submit(
              Operation.RENAME_DEVICE,
              text: names[n],
              device: n.session.view!.device,
            ),
            isTrue,
          );
        }
        for (final n in [b, c]) {
          await open(t, a);
          await tap(t, find.text('邀请设备'));
          await tap(t, find.text('复制邀请'));
          expect(copied?.isNotEmpty, isTrue);
          await open(t, n);
          await tap(t, find.text('加入空间'));
          await t.enterText(find.byType(TextField).last, copied!);
          copied = null;
          await t.pump();
          await tap(t, find.text('申请加入'));
          await visible(t, find.text('等待管理设备确认'));
          expect(find.text(fingerprint(a)), findsOneWidget);
          expect(find.text(fingerprint(n)), findsOneWidget);
          await a.until(
            (d) => d.hasPending() && d.pending.hostId == n.identity,
            'live pending',
          );
          await open(t, a);
          await visible(t, find.text('核对申请设备'));
          expect(find.text(fingerprint(a)), findsOneWidget);
          expect(find.text(fingerprint(n)), findsOneWidget);
          expect(find.text('复制邀请'), findsNothing);
          await tap(t, find.text('指纹一致，允许加入'));
          await n.until((d) => d.role == HostRole.PARTICIPANT, 'UI admission');
        }
        for (final n in names.keys) {
          await n.until(hosts.complete, 'complete directory');
        }
        await visible(t, find.text('3 / 3 台在线'));
        expect(find.byTooltip('移除设备'), findsNWidgets(2));
        for (final remote in [b, c]) {
          expect(
            find.descendant(
              of: find.byType(Dialog),
              matching: find.text(names[remote]!),
            ),
            findsOneWidget,
          );
          final row = find.byKey(ValueKey('host-${remote.identity}'));
          expect(
            find.descendant(of: row, matching: find.text(names[remote]!)),
            findsOneWidget,
          );
        }
        expect(
          find.descendant(
            of: find.byType(WorkspaceSidebar),
            matching: find.text('在线'),
          ),
          findsNWidgets(3),
        );
        await capture('hosts-manager');
        await tap(t, find.byTooltip('关闭'));
        await capture('workspace-devices');
        await open(t, c);
        await visible(t, find.text('3 / 3 台在线'));
        expect(find.text('管理设备'), findsOneWidget);
        expect(find.byTooltip('移除设备'), findsNothing);
        await capture('hosts-member');

        // Reuse the address and display name with an unrelated identity.
        // Only the original manager can restore the authenticated roster.
        final trusted = a.identity;
        await a.stop();
        await other.start();
        expect(
          await other.session.submit(
            Operation.RENAME_DEVICE,
            text: names[a],
            device: other.session.view!.device,
          ),
          isTrue,
        );
        await other.manage(HostAction.CREATE_INVITE);
        await visible(t, find.text('设备身份未通过验证'));
        expect(find.text('重试连接'), findsOneWidget);
        await c.refresh();
        expect(c.directory.managerId, trusted);
        expect(c.directory.peers.every((p) => !p.online), isTrue);
        await capture('hosts-identity');
        await other.stop();
        await a.start();
        expect(a.identity, trusted);
        await tap(t, find.text('重试连接'));
        await c.until(hosts.complete, 'reconnect to pinned manager');
        await visible(t, find.text('3 / 3 台在线'));
        expect(find.text('设备身份未通过验证'), findsNothing);
        await tap(t, find.text('暂停连接'));
        await visible(t, find.text('连接已暂停'));
        await tap(t, find.text('恢复连接'));
        await c.until(hosts.complete, 'UI resume');
        await open(t, a);
        await tap(
          t,
          find.descendant(
            of: find.byKey(ValueKey(b.identity)),
            matching: find.byTooltip('移除设备'),
          ),
        );
        await tap(t, find.text('确认移除'));
        await c.until(
          (d) =>
              d.trustVersion == 4 &&
              d.peers.length == 1 &&
              d.peers.single.hostId == a.identity,
          'UI selective revocation',
        );
        await b.until((d) => d.peers.every((p) => !p.online), 'UI revocation');
        expect(t.takeException(), isNull);
      } finally {
        await t.pumpWidget(const SizedBox());
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
        for (final n in [other, ...names.keys]) {
          if (n.child != null) await n.stop();
        }
        await binding.setSurfaceSize(null);
        debugDefaultTargetPlatformOverride = null;
      }
    },
    skip: !env.containsKey('OA_TEST_NAMESPACES'),
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
