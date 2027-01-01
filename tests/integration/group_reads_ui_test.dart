// Independent desktop Hosts, real group delivery and Flutter client, fixture
// GitHub identity and HTTP coordinator. The screenshot uses test messages.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/main.dart' show OnAgents;
import 'package:onagents/workspace/group_members.dart';
import 'package:onagents/workspace/thread.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

import 'account_smoke.dart' show findAgent, save, until;
import 'desktop_ui_fixture.dart' as ui;
import 'smoke_support.dart' as smoke;

void main() {
  final binding = LiveTestWidgetsFlutterBinding();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;
  testWidgets(
    'an actual group stays unread while looking back and clears on both Hosts at the end',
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
      const thread = 'group/studio';
      const title = '城市声音采集';
      try {
        debugDefaultTargetPlatformOverride = Platform.isMacOS
            ? TargetPlatform.macOS
            : TargetPlatform.linux;
        await ui.fonts();
        await binding.setSurfaceSize(const Size(1220, 740));
        expect(
          await output.moveNext().timeout(const Duration(seconds: 30)),
          isTrue,
        );
        final info = jsonDecode(output.current) as Map;
        ConversationClient client(String name) => ConversationClient(
          NativeTransport('', info['sockets'][name] as String),
          info['owners'][name] as String,
        );
        final a = client('A'), b = client('B');
        await ui.renameFixtureDevice(a, '书房电脑');
        await ui.renameFixtureDevice(b, '客厅工作站');
        await save(a, '林间');
        final homeAgent = await findAgent(b, '林间');
        await save(b, '听雨', avatar: homeAgent.avatar == 2 ? 3 : 2);
        final guest = await findAgent(a, '听雨');
        final target = 'remote/${guest.id}';
        await a.request(
          ConversationCommand(
            action: ConversationAction.SAVE_GROUP,
            thread: thread,
            group: ChatGroup(
              id: 'studio',
              name: title,
              agentIds: ['writer', target],
              lead: target,
            ),
          ),
        );
        await a.send(
          thread,
          '周末想录一段城市清晨的声音。从老街走到江边，能听到哪些声音？列三种，每种不超过十个字。',
          target: target,
          id: a.newId(),
        );
        await until<bool>(
          'first turn finished',
          () async => (await a.read(thread, visibleThrough: 0)).pending == 0
              ? true
              : null,
          seconds: 120,
        );
        for (final text in [
          '先留一段没有人声的环境音。',
          '第一段想录拉开卷帘门的声音。',
          '再去巷子口，等第一辆自行车经过。',
          '如果有风，给麦克风装上防风罩。',
          '到渡口后留意船靠岸时的水声。',
          '录完每一段都记下时间和地点。',
          '最后在桥下录两分钟的回声。',
          '素材先留在本机，晚上再整理。',
        ]) {
          await a.send(thread, text, id: a.newId());
        }
        Future<ConversationView> replica(int count) =>
            until<ConversationView>('replica $count', () async {
              if (!(await b.read('')).groups.any((g) => g.id == 'studio')) {
                return null;
              }
              final v = await b.read(thread, visibleThrough: 0);
              return v.messages.length == count && v.pending == 0 ? v : null;
            }, seconds: 100);
        final initial = await replica(10);
        expect(initial.unread[thread], 10);
        Future<void> openWindow(ConversationClient client) async {
          await t.pumpWidget(const SizedBox.shrink());
          await t.pumpAndSettle();
          await t.pumpWidget(
            RepaintBoundary(
              key: ui.frame,
              child: OnAgents(
                auth: ui.SignedInFixture(client.owner, '林彦'),
                transport: client.transport,
              ),
            ),
          );
          await ui.visible(t, find.byType(ThreadPane));
          await ui.visible(t, find.text(title));
        }

        await openWindow(b);
        await until<bool>(
          'first actual UI read',
          () async =>
              (await b.read('')).unread.containsKey(thread) ? null : true,
        );
        await until<bool>(
          'first read reaches the other host',
          () async =>
              (await a.read('')).unread.containsKey(thread) ? null : true,
          seconds: 65,
        );
        final list = find
            .descendant(
              of: find.byType(ThreadPane),
              matching: find.byType(ListView),
            )
            .first;
        await t.drag(list, const Offset(0, 1450));
        await t.pumpAndSettle();
        await a.send(
          thread,
          '请用一句简短的中文给这段声音日记起个标题。只写标题。',
          target: target,
          id: a.newId(),
        );
        final later = await replica(12);
        expect(later.messages.last.state, ChatState.POSTED);
        expect(later.unread[thread], 2);
        final button = find.text('2 条新消息');
        await ui.visible(t, button);
        expect((await a.read('')).unread[thread], 1);
        await ui.capture('group-read-history');
        await ui.tap(t, button);
        final controller = t.widget<ListView>(list).controller!;
        expect(
          controller.position.extentAfter,
          lessThanOrEqualTo(2),
          reason: 'A lazy list must converge on the real end',
        );
        await until<bool>('B committed its displayed page', () async {
          await t.pump(const Duration(milliseconds: 100));
          return (await b.read('')).unread.containsKey(thread) ? null : true;
        }, seconds: 15);
        await until<bool>(
          'read from the foreground through B reaches A',
          () async {
            await t.pump(const Duration(milliseconds: 100));
            return (await a.read('')).unread.containsKey(thread) ? null : true;
          },
          seconds: 65,
        );
        await t.pumpAndSettle();
        expect((await b.read('')).unread.containsKey(thread), isFalse);
        expect(button, findsNothing);
        expect(
          find.textContaining(later.messages.last.text, findRichText: true),
          findsWidgets,
        );
        await ui.capture('group-read-latest');

        Future<void> control(String action) async {
          process.stdin.writeln(jsonEncode({'action': action}));
          await process.stdin.flush();
          expect(
            await output.moveNext().timeout(const Duration(seconds: 8)),
            isTrue,
          );
          expect(jsonDecode(output.current), isTrue);
        }

        // Freeze the first mock stream so CI never depends on the speed
        // of inference. An optional GGUF instead runs all three model calls.
        final simulate = !ui.env.containsKey('ONAGENTS_TEST_GGUF');
        if (simulate) await control('hold');
        await binding.setSurfaceSize(const Size(1400, 830));
        await t.pumpAndSettle();
        await ui.tap(t, find.byTooltip('群成员'));
        final panel = find.byType(GroupMembers);
        Finder within(Finder child) =>
            find.descendant(of: panel, matching: child);
        expect(within(find.text('空闲')), findsNWidgets(2));
        final started = await a.request(
          ConversationCommand(
            action: ConversationAction.START_GOAL,
            thread: thread,
            text: '把老街到江边的声音采集路线整理成一份简短的录音清单。',
          ),
        );
        final observed = <int>{};
        await until<bool>('member states follow the actual goal', () async {
          await t.pump(const Duration(milliseconds: 150));
          final state = t.widget<ThreadPane>(find.byType(ThreadPane)).state;
          final goal = state.goal;
          if (goal == null || goal.id != started.goal.id) return null;
          expect(goal.state, isNot(GoalState.GOAL_FAILED), reason: goal.error);
          if (goal.state == GoalState.GOAL_SUCCEEDED) return true;
          if (goal.current >= goal.steps.length) return null;
          final step = goal.steps[goal.current];
          final working = find.descendant(
            of: find.byKey(ValueKey('group-member-${step.memberId}')),
            matching: find.text('忙碌'),
          );
          if (working.evaluate().isEmpty) return null;
          expect(within(find.text('忙碌')), findsOneWidget);
          if (observed.add(goal.current)) {
            if (goal.current == 1) {
              expect(within(find.text('等待协助')), findsOneWidget);
            }
            await t.pumpAndSettle();
            expect(controller.position.extentAfter, lessThanOrEqualTo(2));
            await ui.capture('group-members-${goal.current}');
            if (goal.current == 1 && ui.env.containsKey('OA_TEST_PICTURES')) {
              await binding.setSurfaceSize(const Size(390, 780));
              await t.pumpAndSettle();
              await ui.capture('group-members-phone');
              await binding.setSurfaceSize(const Size(1400, 830));
              await t.pumpAndSettle();
            }
            if (simulate && goal.current == 0) await control('release');
          }
          return null;
        }, seconds: 240);
        expect(observed, isNotEmpty);
        if (simulate) expect(observed, contains(0));
        await t.pumpAndSettle();
        expect(within(find.text('空闲')), findsNWidgets(2));
        expect(within(find.text('忙碌')), findsNothing);
        final finished = await a.read(thread, visibleThrough: 0);
        expect(finished.goal.state, GoalState.GOAL_SUCCEEDED);
        expect(finished.goal.current, 3);
        final completed = t
            .widget<ThreadPane>(find.byType(ThreadPane))
            .state
            .goal!;
        expect(completed.current, finished.goal.current);
        expect(
          completed.steps.map((s) => s.name),
          finished.goal.steps.map((s) => s.name),
        );
        expect(
          completed.steps.map((s) => s.assignment),
          finished.goal.steps.map((s) => s.assignment),
        );
        expect(
          completed.editions.single.body,
          finished.goal.editions.single.body,
        );
        if (!simulate) {
          final task = completed.steps[1];
          expect(task.assignment, isNotEmpty);
          // A model may legitimately choose the bounded fallback on malformed
          // input. Record whether this run actually used a parsed assignment.
          debugPrint(
            'GGUF group assignment parsed: ${task.requires.isNotEmpty}',
          );
        }
        await ui.capture('group-members-done');
        await ui.tap(t, find.byKey(const ValueKey('goal-result')));
        await ui.tap(t, find.text('修改成果'));
        await t.enterText(
          find.byKey(const ValueKey('revision-request')),
          '改成三项清单，每项只写地点和要录的声音，总共不超过八十个字。',
        );
        await t.pumpAndSettle();
        await ui.tap(t, find.text('提交修改'));
        await until<bool>('revised deliverable on the guest', () async {
          await t.pump(const Duration(milliseconds: 150));
          final state = t.widget<ThreadPane>(find.byType(ThreadPane)).state;
          final goal = state.goal;
          if (goal == null) return null;
          expect(goal.state, isNot(GoalState.GOAL_FAILED), reason: goal.error);
          return goal.editions.length == 2 &&
                  goal.state == GoalState.GOAL_SUCCEEDED
              ? true
              : null;
        }, seconds: 200);
        await ui.tap(t, find.text('查看第 2 版成果'));
        await ui.capture('group-editions');
        await ui.tap(t, find.text('对比上一版'));
        expect(find.text('v1'), findsOneWidget);
        expect(find.text('v2'), findsOneWidget);
        await ui.capture('group-difference');
        await ui.tap(t, find.byTooltip('关闭').last);
        await ui.tap(t, find.text('验收第 2 版'));
        await until<bool>('acceptance committed by home and guest', () async {
          await t.pump(const Duration(milliseconds: 200));
          final state = t.widget<ThreadPane>(find.byType(ThreadPane)).state;
          if (state.goal?.accepted != true ||
              state.book.messages.any((m) => m.state == ChatState.PUBLISHING)) {
            return null;
          }
          final home = await a.read(thread, visibleThrough: 0);
          expect(home.goal.accepted, isTrue);
          expect(
            home.messages.where((m) => m.text == '已验收第 2 版成果'),
            hasLength(1),
          );
          return true;
        }, seconds: 70);
        await t.pumpAndSettle();
        await ui.capture('group-accepted');
        final original = (await a.read(
          thread,
          visibleThrough: 0,
        )).groups.singleWhere((g) => g.id == 'studio');
        final from = original.homeDeviceId;
        final to = guest.deviceId;
        final move = ConversationCommand(
          action: ConversationAction.TRANSFER_GROUP,
          thread: thread,
          groupRevision: original.revision,
          target: to,
        );
        final moveId = a.newId();
        await until<bool>('request after all group ACKs', () async {
          try {
            await a.request(move, id: moveId);
            return true;
          } on ChatFailure catch (e) {
            if (!e.message.contains('收齐消息')) rethrow;
            return null;
          }
        }, seconds: 65);
        await until<bool>('B becomes the sole ordering Host', () async {
          await t.pump(const Duration(milliseconds: 200));
          final state = t.widget<ThreadPane>(find.byType(ThreadPane)).state;
          final prior = await a.read(thread, visibleThrough: 0);
          if (prior.hasTransfer() || state.group?.homeDeviceId != to) {
            return null;
          }
          expect(state.goal!.accepted, isTrue);
          expect(state.group!.revision, original.revision + 1);
          expect(state.isGroupGuest, isFalse);
          expect(state.goal!.editions.last.body, prior.goal.editions.last.body);
          return true;
        }, seconds: 110);
        if (find.byType(GroupMembers).evaluate().isEmpty) {
          await ui.tap(t, find.byTooltip('群成员'));
        }
        await ui.tap(t, find.byKey(const ValueKey('show-transfer')));
        await ui.tap(t, find.byKey(ValueKey('transfer-to-$from')));
        await ui.capture('group-transfer');
        await ui.tap(t, find.byKey(const ValueKey('confirm-transfer')));
        await until<bool>('handoff back to A through UI', () async {
          await t.pump(const Duration(milliseconds: 200));
          final state = t.widget<ThreadPane>(find.byType(ThreadPane)).state;
          if (state.transfer != null || state.group?.homeDeviceId != from) {
            return null;
          }
          expect(state.group!.revision, original.revision + 2);
          expect(state.isGroupGuest, isTrue);
          expect(state.goal!.accepted, isTrue);
          expect(
            (await a.read(thread, visibleThrough: 0)).goal.accepted,
            isTrue,
          );
          return true;
        }, seconds: 110);
        await t.pumpAndSettle();
        await ui.capture('group-returned');
        await ui.tap(t, find.byKey(const ValueKey('settings')));
        await ui.tap(t, find.text('会话与同步').first);
        await ui.capture('data-boundaries');
        // Account chat is available without enabling task history uploads.
        expect(find.byKey(const ValueKey('task-sync')), findsNothing);
        await ui.tap(t, find.text('资料与授权').first);
        final toggle = find.byKey(const ValueKey('task-sync'));
        expect(t.widget<Switch>(toggle).value, isFalse);
        await ui.tap(t, toggle);
        await ui.capture('task-sync-consent');
        await ui.tap(t, find.text('保持关闭'));
        expect(t.widget<Switch>(toggle).value, isFalse);
        expect((await b.read('')).taskSync.enabled, isFalse);
        if (ui.env['ONAGENTS_TEST_POSTGREST'] == '1') {
          final device = (await b.read('')).accountDirectory.localDeviceId;
          process.stdin.writeln(
            jsonEncode({'action': 'seed_legacy', 'device': device}),
          );
          expect(
            await output.moveNext().timeout(const Duration(seconds: 10)),
            isTrue,
          );
          expect(jsonDecode(output.current), isTrue);
          await checkTaskCopies(t, info['sockets']['B'] as String, b);
        }

        // Reopen the originating Host without inheriting B's Navigator,
        // scroll state or cached revision. Both clients must see the same
        // accepted versions even after transferring ownership twice.
        final guestView = await b.read(thread, visibleThrough: 0);
        await openWindow(a);
        await ui.tap(t, find.text(title).first);
        // Opening A can now restore the reading position from before the
        // handoff. The result is a lazily built row, so navigate to it as a
        // reader would. Still require the actual accepted row and its diff.
        await until<bool>('reopened home displays the accepted goal', () async {
          await t.pump(const Duration(milliseconds: 180));
          final state = t.widget<ThreadPane>(find.byType(ThreadPane)).state;
          return state.selected == thread && state.goal?.accepted == true
              ? true
              : null;
        });
        await t.pumpAndSettle();
        final accepted = find.text('查看第 2 版成果');
        if (accepted.evaluate().isEmpty) {
          await t.dragUntilVisible(accepted, list, const Offset(0, -360));
        }
        await ui.visible(t, accepted);
        final homeView = t.widget<ThreadPane>(find.byType(ThreadPane)).state;
        expect(homeView.goal!.accepted, isTrue);
        expect(
          homeView.goal!.editions.map((e) => e.body),
          guestView.goal.editions.map((e) => e.body),
        );
        expect(
          homeView.book.messages.where((m) => m.text == '已验收第 2 版成果'),
          hasLength(1),
        );
        expect(
          guestView.messages.where((m) => m.text == '已验收第 2 版成果'),
          hasLength(1),
        );
        await ui.tap(t, find.text('查看第 2 版成果'));
        await ui.visible(t, find.text('第 2 版已验收'));
        await ui.tap(t, find.text('对比上一版'));
        expect(find.text('v1'), findsOneWidget);
        expect(find.text('v2'), findsOneWidget);
        await ui.capture('group-home-difference');
        expect(t.takeException(), isNull);
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
        await process.stdin.close();
        await output.cancel();
        final code = await process.exitCode.timeout(
          const Duration(seconds: 20),
        );
        await errors.cancel();
        debugDefaultTargetPlatformOverride = null;
        expect(code, 0);
      }
    },
    skip: !ui.env.containsKey('OA_TEST_HOST'),
    timeout: const Timeout(Duration(minutes: 12)),
  );
}

// Only called with a disposable local PostgREST fixture. The selected
// conversation stays open behind Settings for the entire review.
Future<void> checkTaskCopies(
  WidgetTester t,
  String socket,
  ConversationClient chat,
) async {
  final status = UnixSyncRpcClient(
    socketPath: socket.replaceFirst('host.sock', 'sync.sock'),
  );
  final toggle = find.byKey(const ValueKey('task-sync'));
  final open = find.byKey(const ValueKey('check-task-copies'));
  final close = find.byKey(const ValueKey('close-task-copies'));
  final clear = find.byKey(const ValueKey('delete-task-copies'));
  await ui.tap(t, toggle);
  await ui.tap(t, find.text('仅同步新任务'));
  expect((await chat.read('')).taskSync.enabled, isTrue);
  await smoke.ok(
    socket,
    smoke.command(
      Operation.SAVE_MEMBER,
      member: Member(name: '整理员', instructions: '请用一句话回答。'),
    ),
  );
  final task = smoke.selected(
    await smoke.ok(
      socket,
      smoke.command(Operation.START, text: '请为清晨的声音采集写一句标题。'),
    ),
  );
  await until<bool>('draft completed locally without cloud write', () async {
    final reply = await smoke.send(
      socket,
      smoke.command(Operation.SYNC, task: task.row.id),
    );
    return reply.snapshot.selected.row.stage == Stage.REVIEW &&
            (await status.status())['session_pushes'] == 0
        ? true
        : null;
  }, seconds: 116);
  await ui.tap(t, toggle);
  expect((await chat.read('')).taskSync.enabled, isFalse);
  await ui.tap(t, open);
  await ui.visible(t, clear);
  await ui.capture('task-copy-review');
  await ui.tap(t, close);
  await ui.tap(t, open);
  await ui.tap(t, clear);
  await ui.visible(t, find.textContaining('已从云端删除 1 个会话'));
  await ui.capture('task-copy-deleted');
  await ui.tap(t, close);
  await ui.tap(t, open);
  await ui.visible(t, find.text('这台设备没有云端任务副本。'));
  expect(clear, findsNothing);
  await ui.tap(t, close);
  final original = smoke.selected(
    await smoke.ok(socket, smoke.command(Operation.SYNC, task: task.row.id)),
  );
  expect(original.row.goal, task.row.goal);
}
