// Real independent Host processes plus the production Flutter attachment panel.
// Run from tests/integration with OA_TEST_HOST pointing at onagents-host.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/settings/attachments.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

import 'account_smoke.dart' show findAgent, roster, save, until;
import 'hosts_ui_test.dart' as ui;

void main() {
  final binding = LiveTestWidgetsFlutterBinding();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;
  testWidgets(
    'real Mac Hosts share, preview and withdraw text and image',
    (t) async {
      final process = await Process.start('python3', [
        '-B',
        'account_cluster.py',
        File(ui.env['OA_TEST_HOST']!).absolute.path,
      ]);
      final errors = process.stderr.listen(stderr.add);
      final output = StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );
      try {
        expect(
          await output.moveNext().timeout(const Duration(seconds: 30)),
          isTrue,
        );
        final info = jsonDecode(output.current) as Map;
        final sockets = (info['sockets'] as Map).cast<String, String>();
        final owners = (info['owners'] as Map).cast<String, String>();
        ConversationClient client(String n) =>
            ConversationClient(NativeTransport('', sockets[n]!), owners[n]!);
        final a = client('A'), b = client('B');
        final writer = await save(a, '资料方');
        await save(b, '查看方');
        await Future.wait([findAgent(a, '查看方'), findAgent(b, '资料方')]);
        final target = (await roster(a)).devices.single;
        final sourceDevice = (await roster(b)).devices.single;
        final source = ScopedToolClient.forAgent(
          a.transport,
          owner: a.owner,
          agentId: writer.id,
          revision: writer.revision,
        );
        final sender = DeviceAttachments(a.transport, a.owner, target);
        final receiver = DeviceAttachments(b.transport, b.owner, sourceDevice);

        Future<AttachmentCard> approveShare(
          String name,
          List<int> bytes,
        ) async {
          final root = (await source.list()).workspace;
          final path = await File('$root/$name').writeAsBytes(bytes);
          final receipt = await source.prepare(
            kind: AccessKind.ACCESS_READ,
            directory: '',
            target: path.uri.pathSegments.last,
            seconds: 300,
          );
          await source.allow(receipt.receipt);
          await until<bool>('source receipt ready', () async {
            final r = (await source.list(
              receipt.receipt,
            )).items.firstWhere((item) => item.id == receipt.receipt);
            return r.phase == AccessPhase.ACCESS_READY ? true : null;
          });
          await sender.offer(source, receipt.receipt);
          return (await receiver.list()).cards.single;
        }

        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        await ui.fonts();
        await binding.setSurfaceSize(const Size(620, 680));
        await t.pumpWidget(
          RepaintBoundary(
            key: ui.frame,
            child: MaterialApp(
              home: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(20),
                  child: SizedBox(
                    width: 540,
                    child: DeviceAttachmentsPanel(
                      transport: b.transport,
                      owner: b.owner,
                      peer: sourceDevice,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await ui.visible(t, find.text('没有可用附件。'));

        final textCard = await approveShare(
          'shared-note.txt',
          utf8.encode('fixture-only text'),
        );
        await t.pumpAndSettle();
        await ui.tap(t, find.byTooltip('刷新附件'));
        await ui.visible(t, find.text('shared-note.txt'));
        await ui.capture('theme-attachment-text-list');
        await ui.tap(t, find.text('打开预览'));
        await ui.tap(t, find.byType(FilledButton).last);
        await ui.visible(t, find.text('fixture-only text'));
        await ui.capture('theme-attachment-text-preview');
        expect(find.text('fixture-only text'), findsOneWidget);
        await sender.withdraw(textCard);
        await ui.tap(t, find.byTooltip('刷新附件'));
        await ui.visible(t, find.text('没有可用附件。'));

        const png =
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
        final imageCard = await approveShare(
          'shared-image.png',
          base64Decode(png),
        );
        await t.pumpAndSettle();
        await ui.tap(t, find.byTooltip('刷新附件'));
        await ui.visible(t, find.text('shared-image.png'));
        await ui.tap(t, find.text('打开预览'));
        await ui.tap(t, find.byType(FilledButton).last);
        await ui.visible(t, find.byType(Image));
        await ui.capture('theme-attachment-image-preview');
        expect(find.byType(Image), findsOneWidget);
        // Let the receiver drop out of the real roster, then withdraw locally.
        // No stale request may be delivered after its process comes back.
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
        Future<AccountDevice> setReceiver(bool online) async {
          process.stdin.writeln(
            jsonEncode({'action': online ? 'online' : 'offline', 'host': 'B'}),
          );
          await process.stdin.flush();
          expect(
            await output.moveNext().timeout(const Duration(seconds: 10)),
            isTrue,
          );
          expect(jsonDecode(output.current), isTrue);
          return until<AccountDevice>(
            'paired receiver online=$online',
            () async {
              final directory = await roster(a);
              if (!directory.ready) return null;
              return directory.devices
                  .where(
                    (d) =>
                        d.id == target.id &&
                        d.hostId == target.hostId &&
                        d.online == online,
                  )
                  .firstOrNull;
            },
            seconds: 85,
          );
        }

        final offline = await setReceiver(false);
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: DeviceAttachmentsPanel(
                transport: a.transport,
                owner: a.owner,
                peer: offline,
                availability: () => offline.online
                    ? AttachmentAvailability.online
                    : AttachmentAvailability.offline,
              ),
            ),
          ),
        );
        await ui.visible(t, find.textContaining('对方离线'));
        await ui.visible(t, find.text('shared-image.png'));
        expect(find.text('打开预览'), findsNothing);
        await ui.tap(t, find.text('撤回'));
        await ui.tap(t, find.text('撤回附件'));
        await ui.visible(t, find.text('没有可用附件。'));
        expect((await sender.outbox()).cards, isEmpty);
        await setReceiver(true);
        await findAgent(b, '资料方');
        final reconnected = DeviceAttachments(
          b.transport,
          b.owner,
          sourceDevice,
        );
        expect((await reconnected.list()).cards, isEmpty);
        await expectLater(
          reconnected.open(imageCard),
          throwsA(isA<AttachmentFailure>()),
        );
        expect(t.takeException(), isNull);
        stdout.writeln(
          'PASS  Mac IPC, Flutter text and image review, offline withdrawal and reconnect',
        );
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
        debugDefaultTargetPlatformOverride = null;
        await binding.setSurfaceSize(null);
        await process.stdin.close();
        await output.cancel();
        final code = await process.exitCode.timeout(
          const Duration(seconds: 20),
          onTimeout: () {
            process.kill();
            return -1;
          },
        );
        await errors.cancel();
        expect(code, 0);
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
    skip: !ui.env.containsKey('OA_TEST_HOST'),
  );
}
