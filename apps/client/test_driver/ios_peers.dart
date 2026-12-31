// Debug entry point for tool/check_ios_peers.py. Not imported by lib/main.dart.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/settings/settings_page.dart';
import 'package:onagents/main.dart' show OnAgents;
import 'package:onagents/workspace/controller.dart';
import 'package:onagents/workspace/thread.dart';
import 'package:onagents/workspace/workspace_page.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart'
    show buildTheme, setDesignDarkMode;

// The test injects only the loopback fixture endpoints. Exercise the actual
// platform browser, PKCE exchange, Keychain and native controller.
// ignore: implementation_imports
import 'package:onagents_platform/src/auth/github_auth.dart' show GitHubLogin;
// ignore: implementation_imports
import 'package:onagents_platform/src/auth/native_auth.dart' show ChannelAuth;
// ignore: implementation_imports
import 'package:onagents_platform/src/auth/supabase.dart' show AuthProject;

class _Safari extends ChannelAuth {
  _Safari(this.browser) : super.ios();
  final Uri browser;
  @override
  Future<Uri> authorize(Uri url) => super.authorize(
    url.replace(scheme: browser.scheme, host: browser.host, port: browser.port),
  );
}

void check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

final documents = Directory.systemTemp;
File file(String name) => File('${documents.path}/$name');
String stage = 'bootstrap';
FlutterErrorDetails? frameworkError;

void report(String event, [Map<String, dynamic> data = const {}]) {
  final temp = file('status.tmp');
  temp.writeAsStringSync(jsonEncode({'event': event, 'stage': stage, ...data}));
  temp.renameSync(file('status.json').path);
}

Future<void> wait(
  String label,
  FutureOr<bool> Function() ready, {
  int seconds = 45,
}) async {
  stage = label;
  report('running');
  final watch = Stopwatch()..start();
  while (watch.elapsed.inSeconds < seconds) {
    if (frameworkError != null) throw StateError('Flutter framework error');
    if (await ready()) return;
    await Future<void>.delayed(const Duration(milliseconds: 220));
  }
  throw TimeoutException(label);
}

Future<void> settle() =>
    Future<void>.delayed(const Duration(milliseconds: 520));

Future<void> checkpoint(
  String label, [
  Map<String, dynamic> data = const {},
]) async {
  stage = label;
  await settle();
  if (frameworkError != null) throw StateError('Flutter framework error');
  report('checkpoint', data);
  final ack = file('ack-$label');
  for (var attempt = 0; attempt < 600; attempt++) {
    if (ack.existsSync()) {
      ack.deleteSync();
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  throw TimeoutException(label);
}

class _LifecycleProbe with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    file('lifecycle.tmp')
      ..writeAsStringSync(jsonEncode({'state': state.name, 'pid': pid}))
      ..renameSync(file('lifecycle.json').path);
  }
}

class _SettingsFixture extends WorkspaceController {
  _SettingsFixture(LocalSession session)
    : super(session, const GitHubAccount('test-owner', '测试', 'owner'));

  @override
  final accountDevices = [
    for (final pin in ['a', 'b'])
      AccountDevice(
        id: 'aaaaaa${pin == 'a' ? 1 : 2}',
        hostId: pin * 64,
        name: '书房 Mac',
        platform: 'macOS',
        online: true,
      ),
  ];
  @override
  bool directoryReady = true;
}

class _NoTransport implements LocalTransport {
  @override
  Future<void> start() async {}
  @override
  Future<Reply> request(Command command) =>
      throw StateError('Unexpected transport request');
}

void _accessibility() {
  final session = LocalSession(_NoTransport())
    ..online = true
    ..view = Snapshot(
      capabilities: HostCapabilities(
        conversations: true,
        harnessManagement: true,
        deviceNaming: true,
        hostInspection: true,
      ),
    );
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      darkTheme: buildTheme(dark: true),
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) {
        setDesignDarkMode(Theme.of(context).brightness == Brightness.dark);
        report('display', {
          'dark': Theme.of(context).brightness == Brightness.dark,
          'contrast': MediaQuery.highContrastOf(context),
          'size': MediaQuery.textScalerOf(context).scale(16),
        });
        return child!;
      },
      home: SettingsPage(
        state: _SettingsFixture(session),
        initial: SettingsSection.devices,
        onSignOut: () async {},
        devices: (_) {},
        manageAgent: (_) {},
        manageGroup: (_) {},
      ),
    ),
  );
}

Future<void> main() async {
  check(
    kDebugMode &&
        Platform.isIOS &&
        documents.path.contains('/CoreSimulator/Devices/'),
    'Requires iOS Simulator',
  );
  report('running');
  final driver = LiveWidgetController(
    WidgetsFlutterBinding.ensureInitialized(),
  );
  WidgetsBinding.instance.addObserver(_LifecycleProbe());
  final original = FlutterError.onError;
  FlutterError.onError = (details) {
    frameworkError ??= details;
    original?.call(details);
  };
  try {
    final config = jsonDecode(file('fixture.json').readAsStringSync()) as Map;
    if (config['accessibility'] == true) {
      _accessibility();
      return;
    }
    Uri endpoint(String name, String scheme) {
      final uri = Uri.parse(config[name]);
      check(
        uri.scheme == scheme &&
            uri.host == '127.0.0.1' &&
            uri.hasPort &&
            uri.userInfo.isEmpty &&
            uri.path.isEmpty &&
            !uri.hasQuery &&
            !uri.hasFragment,
        'Expected an isolated fixture origin',
      );
      return uri;
    }

    final browser = _Safari(endpoint('safari', 'https'));
    final project = AuthProject(
      endpoint('url', 'http').origin,
      config['publishable'],
    );
    check(
      project.key == 'sb_publishable_local_fixture',
      'Requires local fixture',
    );
    final transport = MobileTransport();
    final auth = GitHubLogin(
      platform: browser,
      controller: transport,
      loadProject: () async => project,
    );
    // Keep the real iPad view, services and application tree. Resize only
    // the Flutter content for the split-width part of this simulator test.
    final viewport = ValueNotifier<double?>(null);
    runApp(
      ValueListenableBuilder<double?>(
        valueListenable: viewport,
        child: OnAgents(transport: transport, auth: auth),
        builder: (context, width, child) => LayoutBuilder(
          builder: (context, bounds) {
            final size = Size(width ?? bounds.maxWidth, bounds.maxHeight);
            return ColoredBox(
              color: const Color(0xffe2e9e6),
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox.fromSize(
                  size: size,
                  child: MediaQuery(
                    data: MediaQuery.of(context).copyWith(size: size),
                    child: child!,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    await WidgetsBinding.instance.endOfFrame;
    await _scenario(driver, config, auth, browser, transport, viewport);
    if (frameworkError != null) throw StateError('Flutter framework error');
    report('done');
  } catch (error, stack) {
    // Avoid callback URLs or session material even in diagnostic output.
    report('failed', {
      'type': (frameworkError?.exception ?? error).runtimeType.toString(),
      if (frameworkError != null)
        'assertion': frameworkError!
            .exceptionAsString()
            .split('\n')
            .first
            .substring(
              0,
              frameworkError!
                  .exceptionAsString()
                  .split('\n')
                  .first
                  .length
                  .clamp(0, 235),
            ),
      if (frameworkError != null)
        'layout': frameworkError!
            .toString()
            .split('\n')
            .where(
              (line) =>
                  line.contains('.dart:') ||
                  line.contains('constraints:') ||
                  line.contains('size: Size('),
            )
            .take(12)
            .toList(),
      if (frameworkError != null)
        'origin': frameworkError!.stack.toString().split('\n').take(8).toList(),
      'frames': stack.toString().split('\n').take(8).toList(),
    });
  }
}

Future<void> _scenario(
  LiveWidgetController driver,
  Map config,
  GitHubLogin auth,
  _Safari browser,
  MobileTransport transport,
  ValueNotifier<double?> viewport,
) async {
  Finder key(String id) => find.byKey(ValueKey(id));
  bool shown(Finder f) => f.evaluate().isNotEmpty;
  Future<void> see(Finder f) async {
    final label = f
        .describeMatch(Plurality.many)
        .replaceAll(
          RegExp(r'[0-9a-fA-F]{64}|[0-9a-fA-F]{8}-[0-9a-fA-F-]{27}'),
          '<id>',
        );
    await wait('find $label', () => shown(f));
    await settle();
  }

  Future<void> tap(Finder f) async {
    await see(f);
    await driver.ensureVisible(f.first);
    await Future<void>.delayed(const Duration(milliseconds: 130));
    await driver.tap(f.first);
    await settle();
  }

  Future<void> enter(Finder f, String value) async {
    await see(f);
    final field = find.descendant(of: f, matching: find.byType(EditableText));
    driver
        .state<EditableTextState>(field)
        .userUpdateTextEditingValue(
          TextEditingValue(
            text: value,
            selection: TextSelection.collapsed(offset: value.length),
          ),
          SelectionChangedCause.keyboard,
        );
    FocusManager.instance.primaryFocus?.unfocus();
    await settle();
  }

  final login = find.text('使用 GitHub 登录');
  final phase = config['phase'];
  if (phase == 'signed-out') {
    await see(login);
    check(
      auth.account == null &&
          await browser.read() == null &&
          !shown(find.byType(WorkspacePage)),
      'session survived logout',
    );
    return;
  }
  Future<void> portReleased() async {
    final probe = await ServerSocket.bind(
      InternetAddress.loopbackIPv4,
      browser.redirect.port,
    );
    await probe.close();
  }

  if (phase == 'interrupt') {
    await tap(login);
    await checkpoint('authorizing');
    throw StateError('expected termination during authorization');
  }
  if (phase == 'fresh') {
    await see(login);
    await portReleased();
    check(
      auth.account == null && await browser.read() == null,
      'interrupted authorization persisted a session',
    );
    await tap(login);
    await see(find.text('无法确认本次授权，请重新登录。'));
    check(
      auth.account == null && await browser.read() == null,
      'old callback authorized a new login',
    );
    await portReleased();
    await checkpoint('stale-callback');
    await tap(login);
    await see(find.text('尚未获得 GitHub 授权，请重新登录。'));
    check(
      auth.account == null && await browser.read() == null,
      'denial persisted a session',
    );
    await portReleased();
    await checkpoint('denied');
    await tap(login);
  }
  await see(find.byType(WorkspacePage));
  check(
    auth.account?.id == config['owner'] && await browser.read() != null,
    'wrong session',
  );
  await portReleased();
  final api = ConversationClient(transport, auth.account!.id);
  late AccountDirectory directory;
  final managed = phase == 'rename-restored' || phase == 'delivered';
  await wait('desktop directory and managed profiles', () async {
    directory = (await api.read('')).accountDirectory;
    return directory.ready &&
        directory.devices.length == 2 &&
        directory.devices.every((d) => d.online && d.agents.isNotEmpty) &&
        directory.devices.expand((d) => d.agents).length == (managed ? 3 : 2) &&
        (!managed ||
            directory.devices
                .expand((d) => d.agents)
                .any((a) => a.name == '校对助手'));
  }, seconds: 85);
  String agent(String name) => directory.devices
      .expand((d) => d.agents)
      .singleWhere((a) => a.name == name)
      .id;
  final phone = directory.localDeviceId;
  final lead = agent('主编'), editor = agent('审阅');
  final input = key('message-input');
  final navigation = find.byTooltip('打开导航');
  Future<void> sidebar() async {
    if (shown(navigation)) await tap(navigation);
  }

  Future<void> open(String id) async {
    await sidebar();
    await tap(key('account-agent-$id'));
    await see(input);
  }

  const draft = '未发送的草稿';
  if (phase == 'fresh') {
    await sidebar();
    await see(key('account-agent-$lead'));
    await see(key('account-agent-$editor'));
    if (config['nearby'] == true) {
      final path = transport.nearby!;
      final target = directory.devices.singleWhere(
        (device) => device.agents.any((agent) => agent.id == editor),
      );
      path.browse();
      await wait(
        'Bonjour service bound to registered Mac',
        () => path.peers.values.any(
          (v) => v.id == target.id && v.hostId == target.hostId,
        ),
        seconds: 50,
      );
      path.choose(
        path.peers.entries
            .firstWhere((entry) => entry.value.id == target.id)
            .key,
      );
      await wait(
        'fresh bidirectional certificate checks',
        () => path.verified,
        seconds: 30,
      );
    }
    await checkpoint('directory', {'phone': phone});
    await tap(key('account-agent-$editor'));
    await enter(input, '检查这个测试句子。');
    await tap(find.byTooltip('发送消息'));
    await see(find.text('B · 第 1 次回复'));
    if (config['nearby'] == true) {
      final path = transport.nearby!;
      await wait('sealed LAN receipt and reply', () async {
        final page = await api.read('remote/$editor');
        return path.verified &&
            path.framesSent >= 2 &&
            path.framesReceived >= 1 &&
            page.pending == 0 &&
            page.messages.length == 2;
      }, seconds: 20);
      path.stop();
    } else {
      await enter(input, draft);
      await wait('draft saved locally', () async {
        final view = await api.read('remote/$editor');
        return view.pending == 0 &&
            view.messages.length == 2 &&
            view.draft == draft;
      });
    }
    await checkpoint('private');
    return;
  }

  check(phone == config['phone'], 'phone identity changed on restart');
  const resend = '我会停止这次生成再重发一次。';
  if (phase == 'rename-restored') {
    await open(editor);
    await see(find.text(draft));
    const next = '切回应用后核对这次回复。';
    await enter(input, next);
    await checkpoint('hold-reply');
    await tap(find.byTooltip('发送消息'));
    await checkpoint('pending-reply');
    await wait('reply after foreground', () async {
      final view = await api.read('remote/$editor');
      return view.pending == 0 &&
          view.draft.isEmpty &&
          view.messages.length == 4 &&
          view.messages[1].text == 'B · 第 1 次回复' &&
          view.messages[2].text == next &&
          view.messages.last.text.startsWith('B · 第 ') &&
          view.messages.last.text != view.messages[1].text;
    }, seconds: 85);
    await see(find.text(next));
    check(
      (await api.read('')).accountDirectory.localDeviceId == phone &&
          auth.account?.id == config['owner'] &&
          await browser.read() != null,
      'identity changed on foreground',
    );
    await checkpoint('resumed');
    await enter(input, resend);
    await checkpoint('before-cancel');
    await tap(find.byTooltip('发送消息'));
    await see(find.byTooltip('停止生成'));
    await checkpoint('generating');
    await tap(find.byTooltip('停止生成'));
    await wait('cancel persisted', () async {
      final view = await api.read('remote/$editor');
      return view.messages.length == 6 &&
          view.pending == 0 &&
          view.messages.last.state == ChatState.REPLY_STOPPED;
    });
    await checkpoint('cancelled');
    await enter(input, resend);
    await checkpoint('before-resend');
    await tap(find.byTooltip('发送消息'));
    await checkpoint('lost-receipt');
    return;
  }
  // Exercise a non-bottom reading position after the offline delivery
  // checks. These extra turns must not affect the earlier receipt counts.
  Future<void> readAcrossWindows() async {
    const note = '窗口调整时保留这份草稿';
    final workspace = find.byType(WorkspacePage);
    final list = find
        .descendant(
          of: find.byType(ThreadPane),
          matching: find.byType(ListView),
        )
        .first;
    for (var i = 1; i <= 12; i++) {
      await enter(input, '核对记录 $i');
      await tap(find.byTooltip('发送消息'));
      await wait('received history row $i', () async {
        final view = await api.read('remote/$editor');
        final rows = view.messages;
        return view.pending == 0 &&
            rows.length >= 2 &&
            rows[rows.length - 2].text == '核对记录 $i' &&
            rows.last.state == ChatState.POSTED;
      });
    }
    await enter(input, note);
    await settle();
    final position = driver
        .state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)).first,
        )
        .position;
    // Storage pages contain 16 rows. Load the preceding page through the
    // real thread UI before measuring a non-bottom position on a large iPad.
    position.jumpTo(position.minScrollExtent);
    await tap(find.text('查看更早的消息'));
    await wait('loaded the earlier page', () => position.maxScrollExtent > 900);
    position.jumpTo(position.maxScrollExtent * 0.61);
    await settle();
    check(
      position.extentAfter > 240 && position.pixels > 40,
      'not reading history',
    );
    // Choose a fully visible message near the top, relative to the reading
    // viewport. iPadOS changes the system and window insets independently.
    final bounds = driver.getRect(list);
    final text = find
        .descendant(of: list, matching: find.byType(SelectableText))
        .evaluate()
        .map(
          (element) =>
              (element.widget as SelectableText).textSpan?.toPlainText(),
        )
        .whereType<String>()
        .firstWhere((label) {
          if (!label.startsWith('核对记录 ')) return false;
          final top =
              driver.getRect(find.text(label, findRichText: true)).top -
              bounds.top;
          return top >= 0 && top < 210;
        });
    final anchor = find.text(text, findRichText: true);
    double offset() => driver.getRect(anchor).top - driver.getRect(list).top;
    final baseline = offset();
    for (final phase in ['reading-full', 'reading-narrow', 'reading-back']) {
      final narrow = phase == 'reading-narrow';
      await settle();
      final view = WidgetsBinding.instance.platformDispatcher.views.single;
      final width = view.physicalSize.width / view.devicePixelRatio;
      check(
        viewport.value == null &&
            driver.getSize(workspace).width == width &&
            (narrow ? width < 600 : width >= 795) &&
            shown(navigation) == narrow,
        'unexpected native iPad width $width',
      );
      final saved = await api.read('remote/$editor');
      final messages = saved.messages.toList();
      var page = saved;
      while (page.hasMore) {
        final cursor = messages.first.sequence;
        page = await api.read('remote/$editor', before: cursor);
        check(
          page.messages.isNotEmpty && page.messages.last.sequence < cursor,
          'history cursor did not advance',
        );
        messages.insertAll(0, page.messages);
      }
      check(
        saved.draft == note &&
            messages.length == 32 &&
            messages.map((row) => row.sequence).toSet().length == 32 &&
            shown(find.text(note)) &&
            saved.pending == 0,
        'draft or thread changed',
      );
      check(
        shown(anchor) && driver.getRect(anchor).overlaps(driver.getRect(list)),
        'reading anchor no longer visible',
      );
      final y = offset();
      check(
        (baseline - y).abs() <= 1,
        'reading offset changed: $baseline → $y',
      );
      await checkpoint(phase, {
        'width': width,
        'pixels': view.physicalSize.width,
        'dpr': view.devicePixelRatio,
        'offset': y,
      });
    }
  }

  if (phase == 'delivered') {
    await open(editor);
    await wait('receive after lost receipt and restart', () async {
      final view = await api.read('remote/$editor');
      if (view.pending != 0 || view.messages.length < 8) return false;
      final rows = view.messages;
      check(
        rows.length == 8 &&
            rows[1].text == 'B · 第 1 次回复' &&
            rows[2].text == '切回应用后核对这次回复。' &&
            rows[4].text == resend &&
            rows[5].state == ChatState.REPLY_STOPPED &&
            rows[6].text == resend &&
            rows[7].state == ChatState.POSTED &&
            rows[7].text == config['expectedReply'],
        'cancelled, reordered or repeated turn after restart',
      );
      return true;
    }, seconds: 85);
    await see(find.text(config['expectedReply']));
    await checkpoint('redelivered');
    if (config['nativeWindows'] == true) await readAcrossWindows();
    await sidebar();
    await tap(key('settings'));
    await tap(find.text('设备与 Harness'));
    await see(find.text('随身控制端'));
    await see(find.text('书房工作台'));
    await checkpoint('persisted');
    if (!shown(key('settings-back'))) await tap(find.text('设置'));
    await tap(find.text('登录与安全'));
    await tap(key('sign-out'));
    await tap(find.widgetWithText(FilledButton, '退出'));
    await see(login);
    check(
      auth.account == null && await browser.read() == null,
      'Keychain still contains session',
    );
    await checkpoint('logout');
    return;
  }
  check(phase == 'restore', 'unexpected driver phase');
  final dm = await api.read('remote/$editor');
  check(
    dm.messages.length == 2 &&
        dm.messages.last.text == 'B · 第 1 次回复' &&
        dm.draft == draft &&
        dm.pending == 0,
    'transcript or unsent draft was lost',
  );
  await open(editor);
  await see(find.text(draft));
  final native = config['nativeWindows'] == true;
  final tablet = config['tablet'] == true;
  final workspace = find.byType(WorkspacePage);
  final full = driver.getSize(workspace);
  await checkpoint('restored');
  if (tablet) {
    check(
      full.width >= 795 &&
          full.height > full.width &&
          shown(navigation) == native,
      'expected full iPad portrait workspace',
    );
    await tap(input);
    await wait('draft editor focused', () {
      final editor = find.descendant(
        of: input,
        matching: find.byType(EditableText),
      );
      return driver.state<EditableTextState>(editor).widget.focusNode.hasFocus;
    });
    final narrowWidth = driver.getSize(workspace).width;
    if (native) {
      final view = WidgetsBinding.instance.platformDispatcher.views.single;
      check(
        narrowWidth < 600 &&
            narrowWidth == view.physicalSize.width / view.devicePixelRatio,
        'expected a narrow system window',
      );
    }
    for (final width in native ? <double?>[null] : <double?>[390, null, 390]) {
      viewport.value = width;
      await settle();
      check(
        driver.getSize(workspace).width ==
                (native ? narrowWidth : width ?? full.width) &&
            shown(navigation) == (native || width != null),
        'workspace did not resize',
      );
      await see(find.text(draft));
      final restored = await api.read('remote/$editor');
      check(
        restored.draft == draft &&
            restored.messages.length == 2 &&
            restored.pending == 0,
        'resize sent the draft or changed history',
      );
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await checkpoint('narrow', {
      'width': full.width,
      'contentWidth': native ? narrowWidth : 390,
      if (native) 'buttonTop': driver.getRect(navigation).top,
    });
  }
  if (native) {
    // A Flutter-only tap can pass through iPadOS's window controls. XCUITest
    // must open the drawer with a system gesture before we can select a row.
    await see(key('account-agent-$lead'));
    await checkpoint('navigation');
    await tap(key('account-agent-$lead'));
    await see(input);
  } else {
    await open(lead);
  }
  await tap(find.byTooltip('发起群聊'));
  await tap(key('group-candidate-remote/$editor'));
  await enter(find.widgetWithText(TextField, '为这个群取个名字'), '跨端协作');
  await tap(find.widgetWithText(FilledButton, '创建'));
  await wait(
    'iOS creates shared group',
    () async => (await api.read('')).groups.length == 1,
  );
  final group = (await api.read('')).groups.single;
  check(
    group.homeDeviceId == phone &&
        group.lead == 'remote/$lead' &&
        group.agentIds.length == 2 &&
        group.agentIds.contains('remote/$editor'),
    'wrong group',
  );
  final thread = 'group/${group.id}';
  await enter(input, '蓝鹭活动的场地确认了吗？');
  await tap(find.byTooltip('选择回复成员'));
  await tap(find.textContaining('@审阅 ·'));
  await tap(find.byTooltip('发送消息'));
  await see(find.text('B · 第 2 次回复'));
  await checkpoint('mention');
  if (tablet) {
    viewport.value = null;
    await settle();
    check(
      !shown(navigation) && driver.getSize(workspace).width >= 795,
      'iPad rail did not return',
    );
    await see(find.text('B · 第 2 次回复'));
    await checkpoint('expanded');
  }
  final compactGoal = find.byTooltip('提交目标');
  await tap(shown(compactGoal) ? compactGoal : find.text('提交目标'));
  await enter(key('goal-objective'), '核对活动安排并汇总。');
  await tap(key('start-goal'));
  Future<ConversationView> complete(int rows) async {
    late ConversationView view;
    await wait('posted $rows rows', () async {
      view = await api.read(thread);
      return view.pending == 0 &&
          view.messages.length >= rows &&
          view.goal.state == GoalState.GOAL_SUCCEEDED &&
          view.messages.every((m) => m.state == ChatState.POSTED);
    }, seconds: 100);
    check(view.messages.length == rows, 'duplicate messages');
    return view;
  }

  final first = await complete(6);
  check(
    first.goal.steps.length == 3 && first.messages.last.text.startsWith('A · '),
    'expected planning, execution and synthesis',
  );
  await see(key('goal-result'));
  await checkpoint('goal', {'thread': thread});
  final second = await complete(8);
  check(
    second.goal.editions.length == 2 &&
        second.goal.editions.last.request == '附上具体地点。',
    'unexpected revision',
  );
  await see(find.textContaining('第 2 版待验收'));
  await tap(key('goal-result'));
  await see(find.text('验收第 2 版'));
  await checkpoint('revision');
  await tap(find.text('验收第 2 版'));
  final accepted = await complete(9);
  check(
    accepted.goal.accepted && accepted.messages.last.text == '已验收第 2 版成果',
    'unexpected acceptance',
  );
  await checkpoint('accepted');
  if (config['denyNotifications'] == true) {
    final initial = await SystemNotifications.instance.refresh();
    check(
      !initial.enabled &&
          !initial.canNotify &&
          initial.authorization ==
              SystemNotificationAuthorization.notDetermined,
      'unexpected notification access before explicit opt-in',
    );
    await checkpoint('notifications-default');
  }
  await sidebar();
  await tap(key('settings'));
  if (config['denyNotifications'] == true) {
    await tap(find.text('通知').first);
    final toggle = key('system-notifications-enabled');
    await see(toggle);
    check(
      !driver.widget<Switch>(toggle).value,
      'notification switch defaulted on',
    );
    await tap(toggle);
    await checkpoint('notifications-prompt');
    await see(find.textContaining('系统已关闭通知'));
    final denied = await SystemNotifications.instance.refresh();
    check(
      denied.authorization == SystemNotificationAuthorization.denied &&
          !denied.enabled &&
          !denied.canNotify &&
          !driver.widget<Switch>(toggle).value,
      'notification denial not respected',
    );
    await checkpoint('notifications-denied');
    if (shown(key('settings-back'))) {
      await tap(key('settings-back'));
    } else {
      await tap(find.text('设置'));
    }
  }
  await tap(find.text('设备与 Harness'));
  await see(find.text('这台设备仅用于控制，未提供 ACP 服务。'));
  final desktop = directory.devices.singleWhere((d) => d.name == '书房 Mac');
  final row = key('settings-host-${desktop.hostId}');
  await see(row);
  await checkpoint('devices');
  await tap(find.descendant(of: row, matching: find.text('书房 Mac')));
  final query = key('query-host-status');
  await see(query);
  check(!shown(find.textContaining('onagents-harness')), 'unrequested report');
  await tap(query);
  await see(find.textContaining('onagents-harness'));
  await see(find.textContaining('ACP v1 · stdio'));
  await see(find.textContaining('ACP v2（预览）'));
  await see(find.text('默认模型已配置'));
  await checkpoint('acp');
  await tap(find.byTooltip('关闭'));
  await tap(key('manage-host-${desktop.hostId}'));
  await see(find.textContaining('无管理权限'));
  check(!shown(key('harness-onagents')), 'inspection became management');
  if (config['attachments'] == true) {
    final attachments = key('device-attachments-${desktop.id}');
    final empty = find.text('没有可用附件。');
    final refresh = find.byTooltip('刷新附件');
    final preview = find.textContaining('只读预览 ·');
    final body = find.byWidgetPredicate(
      (w) =>
          w is SelectableText &&
          (w.data ?? '').contains('<script>throw Error()</script>'),
    );
    Future<void> openPreview() async {
      await tap(find.text('打开预览'));
      await see(find.text('打开只读预览？'));
      await tap(find.text('打开预览').last);
    }

    await tap(attachments);
    await see(empty);
    await checkpoint('attachments-empty');
    await tap(refresh);
    await see(find.text('设备自检.txt'));
    check(!shown(preview) && !shown(body), 'directory disclosed the file');
    await checkpoint('attachments-listed');
    await openPreview();
    await tap(find.text('取消'));
    await wait('attachment cancelled', () => !shown(find.text('取消')));
    check(!shown(preview), 'cancelled preview remained visible');
    await checkpoint('attachments-cancelled');
    await tap(refresh);
    await wait('directory refreshed', () => !shown(find.text('取消')));
    await openPreview();
    await see(body);
    await driver.ensureVisible(body.first);
    await checkpoint('attachment-text');
    await wait(
      'withdrawn preview disappeared',
      () => !shown(preview) && !shown(body) && shown(empty),
      seconds: 20,
    );
    await checkpoint('attachment-text-cleared');
    await tap(refresh);
    await see(find.text('OnAgents.png'));
    check(!shown(preview), 'image opened without a user gesture');
    await openPreview();
    await see(find.text('只读预览 · image/png'));
    final icon = find.byWidgetPredicate(
      (w) => w is Image && (w.image is ResizeImage || w.image is MemoryImage),
    );
    await see(icon);
    await driver.ensureVisible(icon.last);
    await checkpoint('attachment-image');
    await wait(
      'revoked source disappeared',
      () => !shown(preview) && !shown(icon) && shown(empty),
      seconds: 20,
    );
    await checkpoint('attachments-revoked');
    await tap(find.byTooltip('关闭').last);
    await see(find.textContaining('无管理权限'));
    check(!shown(key('harness-onagents')), 'attachment granted management');
  }
  await checkpoint('manager-denied');
  await tap(key('refresh-harnesses'));
  await see(key('harness-onagents'));
  if (config['remoteModels'] == true) {
    final trigger = key('device-models');
    final refresh = find.byTooltip('刷新模型');
    final usage = find.textContaining('本账号在这台设备最近');
    final resources = find.textContaining('可用内存');
    final denied = find.textContaining('单独授权模型访问');
    await tap(trigger);
    await see(denied);
    check(
      !shown(usage) && !shown(resources) && !shown(key('model-change')),
      'ordinary Harness permission exposed private resources',
    );
    check(!shown(key('model-share')), 'phone may not mint a model grant');
    await checkpoint('models-denied');
    await tap(refresh);
    await see(resources);
    await see(usage);
    check(
      !shown(denied) && !shown(key('model-change')),
      'read permission exposed controls',
    );
    check(shown(find.textContaining('Qwen3 1.7B')), 'missing model name');
    final report = await DeviceModels(
      transport,
      api.owner,
      desktop,
    ).perform(ModelAction.MODEL_READ);
    check(
      report.state == ModelState.MODEL_ALLOWED &&
          report.scope == ModelAction.MODEL_READ &&
          report.usageReady &&
          report.recentCalls > 0 &&
          report.apiReady &&
          report.apiDefault &&
          report.size > 1000000000 &&
          report.memoryMib > 0 &&
          report.diskMib > 0,
      'missing live Host metrics',
    );
    final memory = driver.widget<Text>(resources.first).data!;
    final tokens = driver.widget<Text>(usage.first).data!;
    check(
      memory.contains('可用磁盘') &&
          memory.contains('MiB') &&
          tokens.contains('${report.recentCalls} 次推理') &&
          tokens.contains('输入 ${report.inputTokens}') &&
          tokens.contains('输出 ${report.outputTokens} token'),
      'rendered totals differ from authenticated receipt',
    );
    final screen = WidgetsBinding.instance.platformDispatcher.views.single;
    final width = screen.physicalSize.width / screen.devicePixelRatio;
    if (!tablet) check(width < 430, 'expected a phone layout');
    check(
      driver.getRect(usage.first).right <= width &&
          driver.getRect(resources.first).left >= 0,
      'resource text outside workspace',
    );
    await driver.ensureVisible(usage.first);
    await checkpoint('models-resources', {
      'calls': report.recentCalls,
      'input': report.inputTokens.toInt(),
      'output': report.outputTokens.toInt(),
      'missing': report.missingUsage,
      'width': width,
    });
    await tap(refresh);
    await see(denied);
    check(
      !shown(resources) &&
          !shown(usage) &&
          !shown(key('model-change')) &&
          shown(key('harness-onagents')),
      'model revocation left stale data or affected Harness access',
    );
    await checkpoint('models-revoked');
    await tap(trigger);
  }
  await tap(key('create-agent-onagents'));
  await enter(key('managed-agent-name'), '校对');
  await tap(key('save-managed-agent'));
  await see(find.text('校对'));
  await tap(find.byTooltip('管理 校对'));
  await tap(find.text('重命名'));
  await enter(key('managed-agent-name'), '校对助手');
  await tap(key('save-managed-agent'));
  await see(find.text('校对助手'));
  await checkpoint('manager-created');
  await tap(key('refresh-harnesses'));
  await see(find.textContaining('无管理权限'));
  check(!shown(key('harness-onagents')), 'revoked directory still visible');
  await checkpoint('manager-revoked');
  await tap(find.byTooltip('关闭'));
  await tap(find.descendant(of: row, matching: find.byTooltip('修改设备名称')));
  final editorField = find.descendant(
    of: find.byType(Dialog),
    matching: find.byType(TextField),
  );
  await see(editorField);
  check(
    driver.widget<TextField>(editorField).controller!.text == '书房 Mac',
    'stale name',
  );
  await enter(editorField, '书房工作台');
  await tap(find.widgetWithText(FilledButton, '保存'));
  await see(find.descendant(of: row, matching: find.text('书房工作台')));
  await checkpoint('renamed');
  await see(find.text('随身控制端'));
  await driver.ensureVisible(find.text('随身控制端').first);
  await settle();
  await checkpoint('both-names');
}
