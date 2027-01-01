// Two isolated Hosts use a loopback model fixture and the production desktop UI.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_chat/onagents_chat.dart';
import 'package:onagents/main.dart' show OnAgents;
import 'package:onagents/workspace/thread.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

import 'account_smoke.dart' show findAgent, save, until;
import 'desktop_ui_fixture.dart' as ui;

void main() {
  final binding = LiveTestWidgetsFlutterBinding();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;
  testWidgets(
    'group goal form sends only the selected answer to the other Host',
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
      const thread = 'group/generated-form-ui';
      const title = '动态表单审核';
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
        final sockets = (info['sockets'] as Map).cast<String, String>();
        final owners = (info['owners'] as Map).cast<String, String>();
        ConversationClient client(String name) => ConversationClient(
          NativeTransport('', sockets[name]!),
          owners[name]!,
        );
        final a = client('A'), b = client('B');
        await save(a, '本机提问者');
        await save(b, '远端成员');
        final remote = await findAgent(a, '远端成员');
        await a.request(
          ConversationCommand(
            action: ConversationAction.SAVE_GROUP,
            thread: thread,
            group: ChatGroup(
              id: 'generated-form-ui',
              name: title,
              agentIds: ['writer', 'remote/${remote.id}'],
              lead: 'writer',
            ),
          ),
        );
        await ui.renameFixtureDevice(a, '表单审核电脑');
        await ui.renameFixtureDevice(b, '协作成员电脑');
        process.stdin.writeln(jsonEncode({'action': 'configure', 'host': 'A'}));
        await process.stdin.flush();
        expect(
          await output.moveNext().timeout(const Duration(seconds: 10)),
          isTrue,
        );
        expect(jsonDecode(output.current), isTrue);
        await until<bool>('fixture inference provider', () async {
          final status = await a.transport.request(
            Command(version: protocolVersion, operation: Operation.SYNC),
          );
          return status.snapshot.apiDefault && status.snapshot.apiReady
              ? true
              : null;
        });
        await t.pumpWidget(
          RepaintBoundary(
            key: ui.frame,
            child: OnAgents(
              auth: ui.SignedInFixture(owners['A']!, '本地测试'),
              transport: a.transport,
            ),
          ),
        );
        await ui.visible(t, find.text(title));
        await ui.tap(t, find.text(title).first);
        await ui.visible(t, find.byType(ThreadPane));

        final countB = await _inferences(process, output, 'B');
        const note = '群内核对标记 37A';
        await ui.visible(t, find.byTooltip('群共享记忆'));
        await ui.tap(t, find.byTooltip('群共享记忆'));
        await t.enterText(find.byKey(const ValueKey('group-note-text')), note);
        await ui.tap(t, find.byKey(const ValueKey('save-group-note')));
        await until<bool>('note saved only on the ordering device', () async {
          final view = await a.read(thread, visibleThrough: 0);
          return view.groupMemory.text == note ? true : null;
        }, seconds: 12);
        expect(
          (await b.read(thread, visibleThrough: 0)).groupMemory.text,
          isEmpty,
        );
        expect(await _inferences(process, output, 'B'), countB);
        await ui.tap(t, find.text('提交目标'));
        await t.enterText(
          find.byKey(const ValueKey('goal-objective')),
          '为展览开场整理一份可核对的介绍。',
        );
        final choice = find.byKey(const ValueKey('goal-group-memory'));
        await ui.visible(t, choice);
        expect(t.widget<CheckboxListTile>(choice).value, isFalse);
        await ui.tap(t, choice);
        await ui.tap(t, find.byKey(const ValueKey('goal-ask-local')));
        await ui.tap(t, find.byKey(const ValueKey('start-goal')));
        await ui.visible(t, find.byKey(const ValueKey('goal-review-progress')));
        await until<bool>('generated form ready in client state', () async {
          final view = await a.read(thread);
          return view.hasReview() &&
                  !view.review.designing &&
                  view.review.hasSurface()
              ? true
              : null;
        });
        final reviewButton = find.text('审核').evaluate().isNotEmpty
            ? find.text('审核')
            : find.text('查看审核');
        await ui.tap(t, reviewButton);
        await ui.visible(t, find.byType(AgentSurface));
        expect(find.textContaining('提问偏好'), findsOneWidget);
        expect(find.text('简短摘要'), findsOneWidget);
        expect(find.text('详细要点'), findsOneWidget);
        expect(find.text('使用这个偏好'), findsOneWidget);
        expect(
          t
              .widget<FilledButton>(
                find.byKey(const ValueKey('approve-goal-review')),
              )
              .onPressed,
          isNull,
          reason: 'required form answer must be collected before approval',
        );

        final short = find.widgetWithText(FilterChip, '简短摘要');
        await ui.tap(t, short);
        expect(t.widget<FilterChip>(short).selected, isTrue);
        await ui.tap(t, find.text('使用这个偏好'));
        await ui.visible(t, find.textContaining('提问偏好：简短摘要'));
        await ui.tap(t, find.byKey(const ValueKey('approve-goal-review')));
        await until<bool>('remote group goal completed', () async {
          final view = await b.read(thread, visibleThrough: 0);
          return view.goal.state == GoalState.GOAL_SUCCEEDED ? true : null;
        }, seconds: 120);
        expect(await _inferences(process, output, 'B'), countB + 1);
        final prompt = (await _inferenceAt(
          process,
          output,
          'B',
          countB + 1,
        )).join('\n');
        expect(prompt, contains('简短摘要'));
        expect(prompt, contains(note));
        expect(
          (await b.read(thread, visibleThrough: 0)).groupMemory.text,
          isEmpty,
        );
        expect(prompt, isNot(contains('详细要点')));
        await until<bool>('ordering device accepted the completion', () async {
          final view = await a.read(thread, visibleThrough: 0);
          return view.goal.state == GoalState.GOAL_SUCCEEDED ? true : null;
        });
        await ui.visible(t, find.text('提交目标'));
        await ui.tap(t, find.byTooltip('群共享记忆'));
        await ui.tap(t, find.text('撤销共享'));
        await ui.visible(t, find.text('撤销群共享记忆？'));
        await ui.tap(t, find.text('撤销共享').last);
        await until<bool>('group note revoked in the UI', () async {
          final view = await a.read(thread, visibleThrough: 0);
          return view.groupMemory.text.isEmpty && view.groupMemory.revision > 1
              ? true
              : null;
        }, seconds: 12);
        expect(await _inferences(process, output, 'B'), countB + 1);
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
    timeout: const Timeout(Duration(minutes: 5)),
  );
}

Future<dynamic> _control(
  Process process,
  StreamIterator<String> output,
  Map<String, dynamic> request,
) async {
  process.stdin.writeln(jsonEncode(request));
  await process.stdin.flush();
  expect(await output.moveNext().timeout(const Duration(seconds: 10)), isTrue);
  return jsonDecode(output.current);
}

Future<int> _inferences(
  Process process,
  StreamIterator<String> output,
  String host,
) async =>
    await _control(process, output, {'action': 'inferences', 'host': host})
        as int;

Future<List<dynamic>> _inferenceAt(
  Process process,
  StreamIterator<String> output,
  String host,
  int request,
) async =>
    await _control(process, output, {
          'action': 'inference-at',
          'host': host,
          'request': request,
        })
        as List<dynamic>;
