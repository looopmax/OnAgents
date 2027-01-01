// A real two-Host group test. The local UI never auto-sends an offline draft.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/main.dart' show OnAgents;
import 'package:onagents/workspace/thread.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

import 'account_smoke.dart' show findAgent, roster, save, until;
import 'desktop_ui_fixture.dart' as ui;

void main() {
  final binding = LiveTestWidgetsFlutterBinding();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;
  testWidgets(
    'offline group scheduler keeps a guest draft until one explicit resumed send',
    (t) async {
      final process = await Process.start(
        'python3',
        [
          '-B',
          'account_cluster.py',
          File(ui.env['OA_TEST_HOST']!).absolute.path,
        ],
        environment: const {'ONAGENTS_TEST_GROUP_MEMBERS': '1'},
      );
      final errors = process.stderr.listen(stderr.add);
      final output = StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );
      const thread = 'group/offline-scheduler';
      const title = '离线调度恢复';
      try {
        debugDefaultTargetPlatformOverride = Platform.isMacOS
            ? TargetPlatform.macOS
            : TargetPlatform.linux;
        await ui.fonts();
        await binding.setSurfaceSize(const Size(1260, 760));
        expect(
          await output.moveNext().timeout(const Duration(seconds: 30)),
          isTrue,
        );
        final info = jsonDecode(output.current) as Map;
        final sockets = (info['sockets'] as Map).cast<String, String>();
        final owners = (info['owners'] as Map).cast<String, String>();
        ConversationClient client(String name) => ConversationClient(
          NativeTransport('', sockets[name]!),
          owners[name]!,
        );
        void mark(String label) {
          stderr.writeln('GROUP_OFFLINE_STEP $label');
        }

        final a = client('A'), b = client('B');
        await ui.renameFixtureDevice(a, '调度电脑');
        await ui.renameFixtureDevice(b, '参与电脑');
        final aDevice = (await a.read('')).accountDirectory.localDeviceId;
        await save(a, '调度员');
        await save(b, '参与者');
        final participant = await findAgent(a, '参与者');
        mark('members-ready');
        await a.request(
          ConversationCommand(
            action: ConversationAction.SAVE_GROUP,
            thread: thread,
            group: ChatGroup(
              id: 'offline-scheduler',
              name: title,
              agentIds: ['writer', 'remote/${participant.id}'],
              lead: 'writer',
            ),
          ),
        );
        await a.send(thread, '恢复测试基线消息。', id: a.newId());
        mark('group-created-and-sent');
        await until<bool>('group replica on B', () async {
          final list = await b.read('');
          if (!list.groups.any((g) => g.id == 'offline-scheduler')) {
            return null;
          }
          final view = await b.read(thread);
          return view.groups.any(
                    (g) =>
                        g.id == 'offline-scheduler' &&
                        g.homeDeviceId == aDevice,
                  ) &&
                  view.messages.length == 1
              ? true
              : null;
        });

        mark('group-replicated');
        await t.pumpWidget(
          RepaintBoundary(
            key: ui.frame,
            child: OnAgents(
              auth: ui.SignedInFixture(owners['B']!),
              transport: b.transport,
            ),
          ),
        );
        await ui.visible(t, find.text(title));
        final threadTitle = find.text(title).first;
        await ui.tap(t, threadTitle);
        await ui.visible(t, find.byType(ThreadPane));
        mark('ui-thread-open');
        final pane = t.widget<ThreadPane>(find.byType(ThreadPane));
        expect(pane.state.group?.homeDeviceId, aDevice);
        expect(pane.state.isGroupGuest, isTrue);

        Future<void> control(String action) async {
          process.stdin.writeln(jsonEncode({'action': action, 'host': 'A'}));
          await process.stdin.flush();
          expect(
            await output.moveNext().timeout(const Duration(seconds: 10)),
            isTrue,
          );
          expect(jsonDecode(output.current), isTrue);
        }

        await control('offline');
        mark('host-offline-command-returned');
        await until<bool>(
          'scheduler A becomes offline in B directory',
          () async {
            final directory = await roster(b);
            final home = directory.devices
                .where((device) => device.id == aDevice)
                .firstOrNull;
            return directory.ready && home != null && !home.online
                ? true
                : null;
          },
          seconds: 90,
        );
        mark('host-offline-in-directory');
        await until<bool>('UI notices offline scheduler', () async {
          await t.pump(const Duration(milliseconds: 200));
          final state = t.widget<ThreadPane>(find.byType(ThreadPane)).state;
          return state.groupHome?.online == false ? true : null;
        }, seconds: 15);
        expect(find.textContaining('调度设备离线'), findsOneWidget);
        expect(find.textContaining('仅在本机排队'), findsOneWidget);
        await ui.capture('group-offline-scheduler');
        mark('ui-notice-offline');

        const draft = '调度端恢复后由我手动发送的草稿。';
        final input = find.byKey(const ValueKey('message-input'));
        await t.enterText(input, draft);
        await until<bool>('draft saved on B while A is offline', () async {
          return (await b.read(thread)).draft == draft ? true : null;
        });
        expect((await b.read(thread)).messages, hasLength(1));
        expect(pane.state.groupPauseReason, contains('离线'));
        mark('draft-saved-offline');

        await control('online');
        mark('host-online-command-returned');
        await until<bool>('scheduler A is online again', () async {
          final directory = await roster(b);
          return directory.ready &&
                  directory.devices.any(
                    (device) => device.id == aDevice && device.online,
                  )
              ? true
              : null;
        }, seconds: 90);
        mark('host-online-in-directory');
        await until<bool>('UI observes the recovered scheduler', () async {
          await t.pump(const Duration(milliseconds: 200));
          return t
                      .widget<ThreadPane>(find.byType(ThreadPane))
                      .state
                      .groupHome
                      ?.online ==
                  true
              ? true
              : null;
        }, seconds: 15);
        expect((await b.read(thread)).messages, hasLength(1));
        expect((await b.read(thread)).draft, draft);
        expect(t.widget<TextField>(input).controller!.text, draft);
        mark('draft-preserved-online');
        await ui.capture('group-offline-recovered');

        await ui.tap(t, find.byTooltip('发送消息'));
        mark('manual-send-tapped');
        await until<bool>(
          'one explicit resumed post reaches both Hosts',
          () async {
            await t.pump(const Duration(milliseconds: 200));
            final home = await a.read(thread);
            final guest = await b.read(thread);
            final matching = home.messages.where((m) => m.text == draft).length;
            return home.pending == 0 &&
                    guest.pending == 0 &&
                    home.messages.length == 2 &&
                    guest.messages.length == 2 &&
                    matching == 1 &&
                    guest.messages.where((m) => m.text == draft).length == 1
                ? true
                : null;
          },
          seconds: 45,
        );
        mark('both-hosts-have-one-new-message');
        final home = await a.read(thread);
        final guest = await b.read(thread);
        expect(home.groups.single.homeDeviceId, aDevice);
        expect(guest.groups.single.homeDeviceId, aDevice);
        expect(home.groups.single.revision, 1);
        expect(guest.groups.single.revision, 1);
        expect(
          find.textContaining('恢复测试基线消息。', findRichText: true),
          findsOneWidget,
        );
        expect(find.textContaining(draft, findRichText: true), findsOneWidget);
        expect(t.takeException(), isNull);
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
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
        debugDefaultTargetPlatformOverride = null;
        expect(code, 0);
      }
    },
    skip: !ui.env.containsKey('OA_TEST_HOST'),
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
