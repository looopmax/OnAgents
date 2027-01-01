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

class _OfflineRestore extends FakeAuth {
  bool offline = true;
  @override
  Future<bool> restore() async {
    if (offline) throw AuthProblem.network;
    return super.restore();
  }
}

class _LogoutFailure extends FakeAuth {
  @override
  Future<void> signOut() async {
    await super.signOut();
    if (logouts == 1) throw AuthProblem.storage;
  }
}

void main() {
  testWidgets('Apple sign-in uses its own action on supported devices', (
    tester,
  ) async {
    final session = LocalSession(MemoryLink(fixture(null)));
    await session.connect();
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: LoginPage(
          session: session,
          phase: LoginPhase.ready,
          problem: null,
          onLogin: () => fail('GitHub should not be called'),
          onApple: () => calls++,
          onCancel: () {},
          onRetry: () {},
        ),
      ),
    );
    await tester.ensureVisible(find.byKey(const ValueKey('sign-in-apple')));
    await tester.tap(find.byKey(const ValueKey('sign-in-apple')));
    expect(calls, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });

  for (final size in const [Size(320, 640), Size(1320, 860), Size(568, 320)]) {
    testWidgets('email registration, verification and sign-in at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final session = LocalSession(MemoryLink(fixture(null)));
      await session.connect();
      final calls = <(String, String, bool)>[];
      await tester.pumpWidget(
        MaterialApp(
          home: LoginPage(
            session: session,
            phase: LoginPhase.ready,
            problem: null,
            onLogin: () {},
            onCancel: () {},
            onRetry: () {},
            onEmail: (email, password, {required register}) async {
              calls.add((email, password, register));
              if (register) return false;
              if (calls.length == 2) throw Exception('sensitive detail');
              return true;
            },
          ),
        ),
      );
      Future<void> tap(String label) async {
        final button = find.text(label);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      await tap('使用邮箱登录或注册');
      await tap('没有账号，去注册');
      await tap('注册账号');
      expect(find.text('请输入有效的邮箱地址。'), findsOneWidget);
      expect(calls, isEmpty);
      final fields = find.byType(TextField);
      await tester.enterText(fields.first, ' hello@example.com ');
      await tester.enterText(fields.last, ' secret ');
      expect(tester.widget<TextField>(fields.last).obscureText, isTrue);
      await tap('注册账号');
      expect(calls.single, ('hello@example.com', ' secret ', true));
      expect(find.textContaining('点击验证链接'), findsOneWidget);
      expect(tester.widget<TextField>(fields.last).controller!.text, isEmpty);
      await tester.enterText(fields.last, ' secret ');
      await tap('登录账号');
      expect(find.textContaining('sensitive detail'), findsNothing);
      expect(find.textContaining('暂时无法连接登录服务'), findsOneWidget);
      await tap('登录账号');
      expect(calls.last, ('hello@example.com', ' secret ', false));
      expect(fields, findsNothing);
      expect(find.text('使用 GitHub 登录'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      session.dispose();
    });
  }
  for (final size in const [Size(320, 640), Size(1320, 860), Size(568, 320)]) {
    testWidgets('GitHub-only provider and a real local status at $size', (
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
      expect(find.textContaining('自动登录'), findsOneWidget);
      expect(find.byType(EditableText), findsNothing);
      final actions = tester
          .widgetList<ButtonStyleButton>(find.bySubtype<ButtonStyleButton>())
          .where((button) => button.enabled);
      expect(actions, hasLength(1));
      expect(
        actions.single.child,
        isA<Text>().having((t) => t.data, 'label', '取消登录'),
      );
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

  testWidgets(
    'a cold start waits for identity verification before showing private data',
    (tester) async {
      final auth = _OfflineRestore();
      await tester.pumpWidget(
        OnAgents(transport: MemoryLink(fixture(null)), auth: auth),
      );
      await tester.pumpAndSettle();
      expect(find.byType(WorkspacePage), findsNothing);
      expect(find.textContaining('请检查网络连接'), findsOneWidget);
      expect(find.byType(EditableText), findsNothing);
      auth.offline = false;
      await tester.ensureVisible(find.text('重新检查登录状态'));
      await tester.tap(find.text('重新检查登录状态'));
      await tester.pumpAndSettle();
      expect(auth.attempts, 0);
      expect(find.byType(WorkspacePage), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a pre-upgrade listener must not receive a restored account or be stopped while busy',
    (tester) async {
      final auth = FakeAuth();
      final link = MemoryLink(
        fixture(Stage.RUNNING)..capabilities.deviceOnly = false,
      );
      await tester.pumpWidget(OnAgents(transport: link, auth: auth));
      await tester.pumpAndSettle();
      expect(auth.restores, 0);
      expect(find.byType(WorkspacePage), findsNothing);
      expect(find.text('本机 Harness · 需要升级'), findsOneWidget);
      expect(find.text('使用 GitHub 登录'), findsNothing);
      await tester.tap(find.text('升级本机服务'));
      await tester.pumpAndSettle();
      expect(find.textContaining('旧版可能上传任务'), findsOneWidget);
      await tester.tap(find.text('确认升级'));
      await tester.pumpAndSettle();
      expect(find.textContaining('仍在工作'), findsOneWidget);
      expect(link.requests.every((c) => c.operation == Operation.SYNC), isTrue);
      expect(auth.restores, 0);
      // A separately upgraded replacement must not be stopped on confirmation.
      await tester.tap(find.text('升级本机服务'));
      await tester.pumpAndSettle();
      link.snapshot = fixture(null);
      await tester.tap(find.text('确认升级'));
      await tester.pumpAndSettle();
      expect(
        link.requests.where((c) => c.operation == Operation.STOP_HOST),
        isEmpty,
      );
      expect(auth.restores, 1);
      expect(find.byType(WorkspacePage), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a failed probe can reconnect without starting GitHub login', (
    tester,
  ) async {
    final auth = FakeAuth(signedIn: false);
    final link = MemoryLink(fixture(null))..dropNext = true;
    await tester.pumpWidget(OnAgents(transport: link, auth: auth));
    await tester.pumpAndSettle();
    expect(find.text('本机 Harness · 未连接'), findsOneWidget);
    final retry = find.text('重试连接');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(find.text('本机 Harness · 已就绪'), findsOneWidget);
    expect(retry, findsNothing);
    expect(link.starts, 0);
    expect(auth.attempts, 0);
    expect(link.requests.map((c) => c.operation), [
      Operation.SYNC,
      Operation.SYNC,
    ]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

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

  testWidgets('a timed out browser attempt returns to a retryable login page', (
    tester,
  ) async {
    final auth = FakeAuth(signedIn: false);
    await tester.pumpWidget(
      OnAgents(transport: MemoryLink(fixture(null)), auth: auth),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('使用 GitHub 登录'));
    auth.login!.completeError(AuthProblem.timeout);
    await tester.pumpAndSettle();

    expect(find.text('授权等待超时，请重新登录。'), findsOneWidget);
    expect(find.text('使用 GitHub 登录'), findsOneWidget);
    expect(find.byType(LocalPage), findsNothing);
    expect(find.byType(EditableText), findsNothing);

    await tester.tap(find.text('使用 GitHub 登录'));
    await tester.pump();
    expect(auth.attempts, 2);
    expect(find.text('正在等待 GitHub 授权'), findsOneWidget);
    expect(find.text('授权等待超时，请重新登录。'), findsNothing);
    auth.login!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(LocalPage), findsOneWidget);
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
