// Real desktop IPC and a local model fixture. Only the OS picker is simulated.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/main.dart' show OnAgents;
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

import 'hosts_ui_test.dart' as ui;
import 'smoke_support.dart' as smoke;

void main() {
  final binding = LiveTestWidgetsFlutterBinding();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;
  testWidgets(
    'task tools require a separate file grant and show local history',
    (t) async {
      final process = await Process.start('python3', [
        '-B',
        'check_task_tools.py',
        '--serve',
        File(ui.env['OA_TEST_HOST']!).absolute.path,
      ]);
      final errors = process.stderr.listen(stderr.add);
      final out = StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );
      const files = MethodChannel('plugins.flutter.io/file_selector');
      final messenger = t.binding.defaultBinaryMessenger;
      try {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        await ui.fonts();
        await binding.setSurfaceSize(const Size(1370, 900));
        expect(
          await out.moveNext().timeout(const Duration(seconds: 20)),
          isTrue,
        );
        final data = jsonDecode(out.current) as Map;
        final socket = data['socket'] as String;
        await smoke.waitFor(
          socket,
          (r) => r.snapshot.apiReady,
          'model fixture ready',
        );
        await smoke.ok(
          socket,
          smoke.command(
            Operation.SAVE_MEMBER,
            member: Member(
              name: '小棠',
              avatar: 1,
              instructions: '先核对场地资料，再给出准确的数字。',
            ),
          ),
        );
        messenger.setMockMethodCallHandler(files, (call) async {
          expect(call.method, 'openFile');
          return [data['sample'] as String];
        });
        await t.pumpWidget(
          RepaintBoundary(
            key: ui.frame,
            child: OnAgents(
              transport: NativeTransport('', socket),
              auth: ui.SignedInFixture(),
            ),
          ),
        );
        await ui.tap(t, find.byKey(const ValueKey('history')));
        await ui.visible(t, find.text('选择资料'));
        await t.enterText(
          find.byType(TextField).first,
          '请帮我核算蓝区座位，确认剧场还能接待多少位观众。',
        );
        await ui.tap(t, find.text('选择资料'));
        await ui.visible(t, find.text('剧场座位表.md'));
        await ui.tap(t, find.text('使用本机工具'));
        await ui.capture('local-tool-choice');
        await ui.tap(t, find.text('发起任务'));
        await ui.visible(t, find.text('允许本次'));
        expect(find.textContaining('按需读取的片段'), findsOneWidget);
        await ui.capture('local-tool-approval');
        await ui.tap(t, find.text('允许本次'));
        await ui.visible(t, find.text('整数计算 · 完成'));
        await t.ensureVisible(find.text('整数计算 · 完成'));
        await t.pumpAndSettle();
        await ui.visible(
          t,
          find.textContaining('合计 42 席。', findRichText: true),
        );
        expect(find.textContaining('OA_TOOL'), findsNothing);
        expect(find.text('按行读取 · 资料 1 · 完成'), findsOneWidget);
        await ui.capture('local-tool-result');
        expect(t.takeException(), isNull);
      } finally {
        messenger.setMockMethodCallHandler(files, null);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
        debugDefaultTargetPlatformOverride = null;
        await binding.setSurfaceSize(null);
        await process.stdin.close();
        await out.cancel();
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
  );
}
