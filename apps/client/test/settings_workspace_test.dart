import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/local/page.dart';
import 'package:onagents/settings/settings_workspace.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'local_test.dart' show MemoryLink, fixture;

String _fakeJwt(Map<String, dynamic> payload) {
  String enc(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return '${enc({'alg': 'HS256'})}.${enc(payload)}.sig';
}

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

void main() {
  testWidgets('settings page renders sections and switches panes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tmp = Directory.systemTemp.createTempSync('oa-settings-ui-');
    addTearDown(() => tmp.deleteSync(recursive: true));

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: SettingsWorkspace(dataDirOverride: tmp.path)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('账户登录'), findsOneWidget);
    expect(find.text('模型接口'), findsOneWidget);
    expect(find.text('本机服务'), findsOneWidget);
    expect(find.text('关于'), findsOneWidget);
    expect(find.text('登录到 Supabase'), findsOneWidget);
    expect(find.text('未登录'), findsWidgets);
    expect(find.text('登录并启用账号同步'), findsOneWidget);
    expect(
      find.text('https://ayfuibribjgawvkhyxpj.supabase.co'),
      findsOneWidget,
    );
    expect(
      find.text('sb_publishable_o6pC27I-1AUuyes-t5m0nw_azbgkrz-'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('settings-nav-model')));
    await tester.pumpAndSettle();
    expect(find.text('模型提供方'), findsOneWidget);
    expect(find.text('保存并应用到本机 Host'), findsOneWidget);
    expect(find.text('测试接口连接'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('settings-nav-local')));
    await tester.pumpAndSettle();
    expect(find.text('服务未连接'), findsWidgets);
    expect(find.text('连接与数据'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('settings-nav-about')));
    await tester.pumpAndSettle();
    expect(find.text('本机数据目录'), findsOneWidget);
    expect(find.text('supabase-account.json'), findsOneWidget);
  });

  testWidgets('settings page fits a narrow window without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tmp = Directory.systemTemp.createTempSync('oa-settings-narrow-');
    addTearDown(() => tmp.deleteSync(recursive: true));

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: SettingsWorkspace(dataDirOverride: tmp.path)),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    for (final section in ['model', 'local', 'about', 'account']) {
      await tester.tap(
        find.byKey(ValueKey('settings-nav-$section')),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: section);
    }
  });

  testWidgets('account login writes session, shows identity and logs out', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tmp = Directory.systemTemp.createTempSync('oa-settings-login-');
    addTearDown(() => tmp.deleteSync(recursive: true));

    final session = SupabaseSession(
      supabaseUrl: 'https://demo.supabase.co',
      anonKey: 'sb_publishable_test',
      refreshToken: 'refresh-1',
      accessToken: _fakeJwt({'email': 'lin@example.com', 'sub': 'user-1'}),
      expiresAt: DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
      userId: 'user-1',
    );
    var logins = 0;
    Future<SupabaseLoginResult> fakeLogin({
      required String url,
      required String anonKey,
      String? email,
      String? password,
      String? refreshToken,
    }) async {
      logins++;
      expect(url, 'https://demo.supabase.co');
      expect(anonKey, 'sb_publishable_test');
      expect(email, 'lin@example.com');
      expect(password, 'secret-pass');
      return SupabaseLoginResult(session: session, status: 200);
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SettingsWorkspace(dataDirOverride: tmp.path, login: fakeLogin),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(_field('Supabase URL'), 'https://demo.supabase.co');
    await tester.enterText(_field('Publishable Key'), 'sb_publishable_test');
    await tester.enterText(_field('邮箱'), 'lin@example.com');
    await tester.enterText(_field('密码'), 'secret-pass');
    await tester.tap(find.text('登录并启用账号同步'));
    await tester.pumpAndSettle();

    expect(logins, 1);
    expect(find.text('lin@example.com'), findsWidgets);
    expect(find.text('已登录'), findsWidgets);
    expect(find.textContaining('登录成功'), findsOneWidget);
    final file = File('${tmp.path}/supabase-account.json');
    expect(file.existsSync(), isTrue);
    expect(file.statSync().mode & 0x3f, 0);

    await tester.tap(find.text('退出登录'));
    await tester.pumpAndSettle();
    expect(find.text('退出账号？'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '退出登录'));
    await tester.pumpAndSettle();
    expect(file.existsSync(), isFalse);
    expect(find.text('未登录'), findsWidgets);
    expect(find.textContaining('已退出登录'), findsOneWidget);
  });

  testWidgets('settings stays inside the app shell and preserves state', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1320, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final link = MemoryLink(fixture(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: LocalPage(transport: link),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('本机工作台'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('settings')));
    await tester.pumpAndSettle();
    expect(find.text('OnAgents'), findsOneWidget);
    expect(find.text('我的小组'), findsOneWidget);
    expect(find.text('设置'), findsWidgets);
    expect(find.text('登录到 Supabase'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('settings-nav-model')));
    await tester.pumpAndSettle();
    expect(find.text('模型提供方'), findsOneWidget);

    await tester.tap(find.byTooltip('返回工作台'));
    await tester.pumpAndSettle();
    expect(find.text('本机工作台'), findsOneWidget);
    expect(find.text('模型提供方'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('settings')));
    await tester.pumpAndSettle();
    expect(find.text('模型提供方'), findsOneWidget);
  });

  testWidgets('account login displays server errors inline', (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tmp = Directory.systemTemp.createTempSync('oa-settings-error-');
    addTearDown(() => tmp.deleteSync(recursive: true));

    Future<SupabaseLoginResult> failingLogin({
      required String url,
      required String anonKey,
      String? email,
      String? password,
      String? refreshToken,
    }) async => const SupabaseLoginResult(
      status: 400,
      error: '登录失败（HTTP 400）：Invalid login credentials',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SettingsWorkspace(
            dataDirOverride: tmp.path,
            login: failingLogin,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(_field('Supabase URL'), 'https://demo.supabase.co');
    await tester.enterText(_field('Publishable Key'), 'sb_publishable_test');
    await tester.enterText(_field('邮箱'), 'lin@example.com');
    await tester.enterText(_field('密码'), 'wrong');
    await tester.tap(find.text('登录并启用账号同步'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Invalid login credentials'), findsOneWidget);
    expect(File('${tmp.path}/supabase-account.json').existsSync(), isFalse);
  });
}
