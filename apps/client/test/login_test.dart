import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/auth/login_page.dart';
import 'package:onagents/local/page.dart';
import 'package:onagents/main.dart';
import 'package:onagents/workspace/workspace_page.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';

import 'fake_auth.dart';
import 'local_test.dart' show MemoryLink, fixture;

class _LogoutFailure extends FakeAuth {
  @override
  Future<void> signOut() async {
    await super.signOut();
    if (logouts == 1) throw AuthProblem.storage;
  }
}

void main() {
  testWidgets(
    'manual return is masked, retryable and discarded when login ends',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final auth = FakeAuth(signedIn: false);
      var submissions = 0;
      auth.manualReturn = (value) {
        submissions++;
        return value == 'accepted';
      };
      await tester.pumpWidget(
        OnAgents(transport: MemoryLink(fixture(null)), auth: auth),
      );
      await tester.pumpAndSettle();
      final manual = find.text('浏览器无法返回？手动完成登录');
      final input = find.byKey(const ValueKey('github-return'));
      expect(manual, findsNothing);
      await tester.tap(find.text('使用 GitHub 登录'));
      await tester.pump();
      expect(manual, findsOneWidget);
      await tester.tap(manual);
      await tester.pump();
      final field = tester.widget<TextField>(input);
      expect(field.obscureText, isTrue);
      expect(field.autocorrect, isFalse);
      await tester.enterText(input, 'invalid');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(field.controller!.text, isEmpty);
      expect(find.textContaining('地址无效'), findsOneWidget);
      await tester.enterText(input, 'accepted');
      await tester.ensureVisible(find.text('继续登录'));
      await tester.tap(find.text('继续登录'));
      await tester.pump();
      expect(input, findsNothing);
      expect(submissions, 2);
      expect(find.text('正在验证 GitHub 身份…'), findsOneWidget);
      await tester.ensureVisible(find.text('取消登录'));
      await tester.tap(find.text('取消登录'));
      await tester.pumpAndSettle();
      expect(manual, findsNothing);
      expect(find.text('使用 GitHub 登录'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final size in const [Size(320, 640), Size(1320, 860), Size(568, 320)]) {
    testWidgets('only GitHub entry and a real local status at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final auth = FakeAuth(signedIn: false);
      final link = MemoryLink(fixture(null), running: false);
      await tester.pumpWidget(OnAgents(transport: link, auth: auth));
      await tester.pumpAndSettle();
      expect(link.starts, 1);
      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.byType(LocalPage), findsNothing);
      expect(find.text('本机 Harness · 已就绪'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      for (final word in ['邮箱', '密码', 'token', 'Supabase', '配置', '跳过', '刷新']) {
        expect(find.textContaining(word), findsNothing);
      }
      final button = find.text('使用 GitHub 登录');
      expect(button, findsOneWidget);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
      expect(auth.attempts, 1);
      expect(find.text('正在等待 GitHub 授权'), findsOneWidget);
      await tester.ensureVisible(find.text('取消登录'));
      await tester.tap(find.text('取消登录'));
      await tester.pumpAndSettle();
      expect(button, findsOneWidget);
      expect(find.byType(LocalPage), findsNothing);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
      auth.login!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsNothing);
      expect(find.byType(LocalPage), findsOneWidget);
      expect(link.starts, 1);
      expect(
        link.requests.where((r) => r.operation == Operation.SYNC),
        hasLength(2),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('login errors never render an exception or private screen', (
    tester,
  ) async {
    final auth = FakeAuth(signedIn: false);
    await tester.pumpWidget(
      OnAgents(transport: MemoryLink(fixture(null)), auth: auth),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('使用 GitHub 登录'));
    auth.login!.completeError(Exception('sensitive detail'));
    await tester.pumpAndSettle();
    expect(find.textContaining('sensitive detail'), findsNothing);
    expect(find.text('使用 GitHub 登录'), findsOneWidget);
    expect(find.byType(LocalPage), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'cancelled login with pending cleanup offers logout before retry',
    (tester) async {
      final auth = FakeAuth(signedIn: false);
      await tester.pumpWidget(
        OnAgents(transport: MemoryLink(fixture(null)), auth: auth),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('使用 GitHub 登录'));
      auth.login!.completeError(AuthProblem.cleanup);
      await tester.pumpAndSettle();
      expect(find.text('退出未完成'), findsOneWidget);
      expect(find.text('使用 GitHub 登录'), findsNothing);
      expect(find.byType(WorkspacePage, skipOffstage: false), findsNothing);
      await tester.tap(find.text('重试退出登录'));
      await tester.pumpAndSettle();
      expect(auth.logouts, 1);
      expect(find.text('使用 GitHub 登录'), findsOneWidget);
      expect(find.textContaining('请重试退出登录'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'failed logout hides private routes until local cleanup succeeds',
    (tester) async {
      final auth = _LogoutFailure();
      await tester.pumpWidget(
        OnAgents(transport: MemoryLink(fixture(null)), auth: auth),
      );
      await tester.pumpAndSettle();
      final workspace = tester.widget<WorkspacePage>(
        find.byType(WorkspacePage),
      );
      Navigator.of(tester.element(find.byType(LocalPage))).push(
        MaterialPageRoute<void>(builder: (_) => const Text('private chat')),
      );
      await tester.pumpAndSettle();
      await workspace.onSignOut();
      await tester.pumpAndSettle();
      expect(find.text('private chat', skipOffstage: false), findsNothing);
      expect(find.byType(WorkspacePage, skipOffstage: false), findsNothing);
      expect(find.text('使用 GitHub 登录'), findsNothing);
      expect(find.text('重试退出登录'), findsOneWidget);
      await tester.tap(find.text('重试退出登录'));
      await tester.pumpAndSettle();
      expect(auth.logouts, 2);
      expect(auth.attempts, 0);
      expect(find.text('使用 GitHub 登录'), findsOneWidget);
      expect(find.text('重试退出登录'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('invalidating a session removes all authenticated routes', (
    tester,
  ) async {
    final auth = FakeAuth();
    await tester.pumpWidget(
      OnAgents(transport: MemoryLink(fixture(null)), auth: auth),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(LocalPage));
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const Text('private page')));
    await tester.pumpAndSettle();
    expect(find.text('private page'), findsOneWidget);
    auth.events.add(AuthProblem.expired);
    await tester.pumpAndSettle();
    expect(find.text('private page', skipOffstage: false), findsNothing);
    expect(find.text('使用 GitHub 登录'), findsOneWidget);
    expect(find.byType(LocalPage, skipOffstage: false), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
