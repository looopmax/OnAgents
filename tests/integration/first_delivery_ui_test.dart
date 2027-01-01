// A disposable desktop Host and loopback model exercise both complete goals.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/main.dart' show OnAgents;
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

import 'desktop_ui_fixture.dart' as ui;

void main() {
  final binding = LiveTestWidgetsFlutterBinding();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;
  for (final count in [1, 2]) {
    final prefix = count == 1 ? 'solo-' : '';
    final calls = count == 1 ? 1 : 3;
    testWidgets(
      '$count member group goal, explicit recheck, historical comparison and acceptance',
      (t) async {
        final process = await Process.start(
          'python3',
          [
            '-B',
            'account_cluster.py',
            File(ui.env['OA_TEST_HOST']!).absolute.path,
          ],
          environment: const {
            'ONAGENTS_TEST_SINGLE_DESKTOP': '1',
            'ONAGENTS_TEST_FIRST_DELIVERY': '1',
          },
        );
        final errors = process.stderr.listen(stderr.add);
        final output = StreamIterator(
          process.stdout
              .transform(utf8.decoder)
              .transform(const LineSplitter()),
        );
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
          final owner = owners['B']!;
          final client = ConversationClient(
            NativeTransport('', sockets['B']!),
            owner,
          );
          final members = <String>[];
          for (final role in ['发布负责人', '测试负责人'].take(count)) {
            final id = client.newId();
            members.add(id);
            await client.request(
              ConversationCommand(
                action: ConversationAction.SAVE_AGENT,
                thread: 'agent/$id',
                agent: ChatAgent(
                  id: id,
                  role: role,
                  style: 'auto',
                  member: Member(name: role, instructions: '核对发布计划与时间。'),
                ),
              ),
            );
          }
          await t.pumpWidget(
            RepaintBoundary(
              key: ui.frame,
              child: OnAgents(
                auth: ui.SignedInFixture(owner),
                transport: client.transport,
              ),
            ),
          );
          await ui.visible(t, find.byTooltip('发起群聊'));
          await ui.capture('${prefix}first-welcome');
          await ui.tap(t, find.byTooltip('发起群聊'));
          final name = find.widgetWithText(TextField, '为这个群取个名字');
          await ui.visible(t, name);
          await t.enterText(name, '发布计划');
          for (final id in members) {
            final candidate = find.byKey(ValueKey('group-candidate-$id'));
            if (!t.widget<CheckboxListTile>(candidate).value!) {
              await ui.tap(t, candidate);
            }
          }
          await ui.capture('${prefix}first-team');
          await ui.tap(t, find.text('创建'));
          await ui.tap(t, find.text('提交目标'));
          final objective = find.byKey(const ValueKey('goal-objective'));
          await ui.visible(t, objective);
          expect(t.widget<TextField>(objective).controller!.text, isEmpty);
          await t.enterText(objective, '原计划本周上线，请核对发布时间并确定试用范围。');
          await t.pumpAndSettle();
          final start = find.byKey(const ValueKey('start-goal'));
          await ui.visible(t, start);
          expect(find.text(count == 1 ? '开始执行' : '开始协作'), findsOneWidget);
          expect(await _inferences(process, output, 'B'), 0);
          await ui.capture('${prefix}first-review');
          await ui.tap(t, start);
          await ui.visible(t, find.text('第 1 版待验收'));
          expect(await _inferences(process, output, 'B'), calls);
          await ui.tap(t, find.text('查看成果'));
          await ui.capture('${prefix}first-actions');
          await ui.tap(t, find.text('重新核查'));
          await t.enterText(
            find.byKey(const ValueKey('recheck-request')),
            '原计划本周上线，最新记录显示延期一周，请核查日期。',
          );
          await t.pumpAndSettle();
          await ui.tap(t, find.text('编辑核查目标'));
          await ui.visible(t, start);
          expect(await _inferences(process, output, 'B'), calls);
          await ui.capture('${prefix}recheck-preview');
          await ui.tap(t, start);
          await ui.visible(t, find.text('第 1 版待验收'));
          await ui.tap(t, find.text('查看成果'));
          await ui.tap(t, find.text('对比核查前原稿'));
          await ui.visible(t, find.text('核查前后对比'));
          expect(find.text('核查前 · v1'), findsOneWidget);
          expect(find.text('核查后 · v1'), findsOneWidget);
          expect(
            find.textContaining('时间：本周。', findRichText: true),
            findsWidgets,
          );
          expect(
            find.textContaining('时间：延期一周', findRichText: true),
            findsWidgets,
          );
          await ui.capture('${prefix}recheck-comparison');
          await ui.tap(t, find.byTooltip('关闭').last);
          await ui.tap(t, find.text('验收第 1 版'));
          await ui.visible(t, find.text('第 1 版已验收'));
          expect(await _inferences(process, output, 'B'), 2 * calls);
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
