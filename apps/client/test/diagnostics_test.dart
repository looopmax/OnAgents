import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/auth/login_page.dart';
import 'package:onagents/diagnostics.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';

import 'local_test.dart' show MemoryLink, fixture;

void main() {
  const privateText =
      'https://example.test/auth?code=PRIVATE&state=secret '
      'Bearer secret /Users/private/chat.txt 未经同意的正文';

  LocalSession setup() {
    final snap = fixture(null);
    snap.member.name = privateText;
    snap.model.fileName = privateText;
    snap.model.error = privateText;
    final session = LocalSession(MemoryLink(snap))
      ..online = true
      ..error = privateText
      ..view = snap;
    addTearDown(session.dispose);
    return session;
  }

  test('version reflects the actual client release', () {
    expect(
      File('pubspec.yaml').readAsLinesSync(),
      contains('version: $diagnosticBuild'),
    );
  });

  test(
    'only typed stages and whitelisted failure reasons can cross the boundary',
    () {
      final session = setup();
      for (final issue in AuthProblem.values) {
        final report = DiagnosticReport.capture(session, login: issue);
        expect(report.preview, contains('login'));
        expect(report.preview, contains('原因  ${issue.name}'));
        for (final word in privateText.split(' ')) {
          expect(report.preview, isNot(contains(word)));
        }
      }
      expect(
        DiagnosticReport.capture(session).preview,
        contains('installation-failed'),
      );
      expect(
        DiagnosticReport.capture(
          session,
          directory: DirectoryHealth.paused,
        ).preview,
        contains('sync-paused'),
      );
      expect(
        DiagnosticReport.capture(session, conversationFailed: true).preview,
        contains('operation-unconfirmed'),
      );
      session.online = false;
      expect(
        DiagnosticReport.capture(session).preview,
        contains('connection-unavailable'),
      );
    },
  );

  testWidgets(
    'login failure offers a preview, then copies only its displayed text',
    (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final session = setup();
      String? sent;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            sent = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      await t.pumpWidget(
        MaterialApp(
          home: LoginPage(
            session: session,
            phase: LoginPhase.ready,
            problem: AuthProblem.timeout,
            onLogin: () {},
            onCancel: () {},
            onRetry: () {},
          ),
        ),
      );
      await t.tap(find.text('查看诊断报告'));
      await t.pumpAndSettle();
      final before = t
          .widget<SelectableText>(find.byType(SelectableText))
          .data!;
      expect(before, contains('timeout'));
      expect(find.text('保存文件'), findsNothing);
      expect(sent, isNull);
      session.online = false;
      await t.tap(find.text('复制报告'));
      await t.pumpAndSettle();
      expect(sent, before);
      expect(sent, isNot(contains('PRIVATE')));
      expect(find.text('已复制本页诊断内容'), findsOneWidget);
      await t.tap(find.text('关闭'));
      await t.pumpAndSettle();
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets('desktop requires affirmative export and hides storage errors', (
    t,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final data = DiagnosticReport.capture(setup());
    final calls = <String>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDiagnostics(
                context,
                data,
                save: (name, text) async {
                  calls.add(text);
                  if (calls.length == 1) throw Exception(privateText);
                  return true;
                },
              ),
              child: const Text('预览'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('预览'));
    await t.pumpAndSettle();
    expect(calls, isEmpty);
    await t.tap(find.text('保存文件'));
    await t.pumpAndSettle();
    expect(find.textContaining('导出失败'), findsOneWidget);
    expect(find.textContaining('PRIVATE'), findsNothing);
    await t.tap(find.text('保存文件'));
    await t.pumpAndSettle();
    expect(find.text('已保存诊断文件'), findsOneWidget);
    expect(calls, [data.preview, data.preview]);
    debugDefaultTargetPlatformOverride = null;
  });
}
