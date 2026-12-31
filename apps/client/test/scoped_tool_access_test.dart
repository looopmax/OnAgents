import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'package:onagents/workspace/scoped_tool_access.dart';

class _Port implements LocalTransport {
  _Port({this.listReceipt});
  final AccessReceipt? listReceipt;
  final commands = <Command>[];
  String rejection = '';
  @override
  Future<void> start() async {}
  @override
  Future<Reply> request(Command command) async {
    commands.add(command);
    final action = command.toolAccess.action;
    if (action == AccessAction.ACCESS_PREPARE && rejection.isNotEmpty) {
      return Reply(version: protocolVersion, error: rejection);
    }
    return Reply(
      version: protocolVersion,
      toolAccess: ToolAccessReply(
        items: action == AccessAction.ACCESS_LIST && listReceipt != null
            ? [listReceipt!]
            : action == AccessAction.ACCESS_PREPARE
            ? [
                AccessReceipt(
                  id: 'r1',
                  phase: AccessPhase.ACCESS_PENDING,
                  target: 'memo.md',
                  kind: command.toolAccess.kind,
                  seconds: command.toolAccess.kind == AccessKind.ACCESS_READ
                      ? 300
                      : 0,
                  expires: 1880000000,
                ),
              ]
            : action == AccessAction.ACCESS_ALLOW
            ? [
                AccessReceipt(
                  id: 'r1',
                  phase: AccessPhase.ACCESS_RUNNING,
                  target: 'memo.md',
                ),
              ]
            : [],
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('single file grants', () {
    const picker = MethodChannel('plugins.flutter.io/file_selector');
    const tools = MethodChannel('dev.looopmax.onagents/scoped-tools.v1');
    const path = '/tmp/selected/测试.txt';
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late _Port port;
    late List<MethodCall> calls;
    setUp(() {
      port = _Port();
      calls = [];
      messenger.setMockMethodCallHandler(
        picker,
        (call) async => call.method == 'openFile' ? [path] : '/tmp/work',
      );
      messenger.setMockMethodCallHandler(tools, (call) async {
        calls.add(call);
        return Uint8List.fromList([3, 7, 8]);
      });
    });
    tearDown(() {
      messenger.setMockMethodCallHandler(picker, null);
      messenger.setMockMethodCallHandler(tools, null);
    });
    Future<void> show(WidgetTester t, {int revision = 2}) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ScopedToolAccessDialog(
              client: ScopedToolClient.forTask(
                port,
                taskId: 9,
                revision: revision,
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    Future<void> tap(WidgetTester t, Finder f) async {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    final mac = TargetPlatformVariant.only(TargetPlatform.macOS);
    final pick = find.text('从设备选择文件');
    final prepare = find.text('准备操作');
    for (final (name, kind) in [
      ('预览文件', AccessKind.ACCESS_READ),
      ('统计行数', AccessKind.ACCESS_COUNT),
      ('排序文本', AccessKind.ACCESS_SORT),
    ]) {
      testWidgets('single grant for $name', (t) async {
        await show(t);
        if (kind != AccessKind.ACCESS_READ) {
          await tap(t, find.text('预览文件'));
          await tap(t, find.text(name).last);
        }
        await tap(t, pick);
        expect(calls.single.method, 'fileBookmark');
        expect(calls.single.arguments, path);
        await tap(t, prepare);
        final cmd = port.commands.last.toolAccess;
        expect(cmd.action, AccessAction.ACCESS_PREPARE);
        expect(cmd.kind, kind);
        expect(cmd.directory, '/tmp/selected');
        expect(cmd.target, '测试.txt');
        expect(cmd.fileBookmark, [3, 7, 8]);
        expect(cmd.directoryBookmark, isEmpty);
        await tap(
          t,
          find.text(kind == AccessKind.ACCESS_READ ? '允许只读 5 分钟' : '允许一次'),
        );
        final followUp = port.commands.last.toolAccess;
        expect(followUp.action, AccessAction.ACCESS_ALLOW);
        expect(followUp.fileBookmark, isEmpty);
        expect(followUp.directoryBookmark, isEmpty);
        await t.pumpWidget(const SizedBox.shrink());
      }, variant: mac);
    }
    for (final name in ['删除文件', '写入文本']) {
      testWidgets('only a directory grant for $name', (t) async {
        await show(t);
        await tap(t, pick);
        await tap(t, find.text('预览文件'));
        await tap(t, find.text(name).last);
        expect(pick, findsNothing);
        await tap(t, find.byTooltip('选择目录'));
        expect(calls.last.method, 'directoryBookmark');
        expect(calls.last.arguments, '/tmp/work');
        final target = find.byType(TextField).at(1);
        if (name == '删除文件') {
          await t.enterText(target, 'sub/file.txt');
          await tap(t, prepare);
          expect(
            port.commands.last.toolAccess.action,
            AccessAction.ACCESS_LIST,
          );
        }
        await t.enterText(target, 'memo.txt');
        if (name == '写入文本') {
          await t.enterText(find.byType(TextField).last, 'test');
        }
        await tap(t, prepare);
        final cmd = port.commands.last.toolAccess;
        expect(cmd.action, AccessAction.ACCESS_PREPARE);
        expect(cmd.directory, '/tmp/work');
        expect(cmd.fileBookmark, isEmpty);
        expect(cmd.directoryBookmark, [3, 7, 8]);
      }, variant: mac);
    }
    testWidgets(
      'edited target drops file permission and revision clears paths',
      (t) async {
        await show(t);
        await tap(t, pick);
        await t.enterText(find.byType(TextField).last, 'other.txt');
        await tap(t, prepare);
        expect(port.commands.last.toolAccess.fileBookmark, isEmpty);
        await tap(t, pick);
        await show(t, revision: 3);
        expect(find.text('测试.txt'), findsNothing);
        expect(find.text('/tmp/selected'), findsNothing);
        await t.enterText(find.byType(TextField).last, 'memo.txt');
        await tap(t, prepare);
        expect(port.commands.last.toolAccess.fileBookmark, isEmpty);
      },
      variant: mac,
    );
    testWidgets('cancel and platform exceptions clear prior selection', (
      t,
    ) async {
      await show(t);
      await tap(t, pick);
      messenger.setMockMethodCallHandler(picker, (call) async => null);
      await tap(t, pick);
      expect(find.text('已取消选择。'), findsOneWidget);
      expect(find.text('测试.txt'), findsNothing);
      messenger.setMockMethodCallHandler(
        picker,
        (call) async =>
            throw PlatformException(code: 'denied', message: 'SECRET'),
      );
      await tap(t, pick);
      expect(find.textContaining('未能取得访问权限'), findsOneWidget);
      expect(find.textContaining('SECRET'), findsNothing);
      expect(calls, hasLength(1));
    }, variant: mac);
    testWidgets('discard a late grant after revision change', (t) async {
      await show(t);
      final pending = Completer<Uint8List>();
      messenger.setMockMethodCallHandler(tools, (call) => pending.future);
      await t.tap(pick);
      await t.pump();
      await show(t, revision: 4);
      pending.complete(Uint8List.fromList([9]));
      await t.pumpAndSettle();
      expect(find.text('测试.txt'), findsNothing);
      expect(port.commands.last.toolAccess.revision, 4);
    }, variant: mac);
    testWidgets(
      'expired grant prompts reselection without exposing raw failures',
      (t) async {
        await show(t);
        await tap(t, pick);
        port.rejection = '所选文件或目录的访问权限已失效，请通过系统窗口重新选择。';
        await tap(t, prepare);
        expect(find.text(port.rejection), findsOneWidget);
        port.rejection = 'SECRET';
        await tap(t, prepare);
        expect(port.commands.last.toolAccess.fileBookmark, isEmpty);
        expect(find.textContaining('SECRET'), findsNothing);
        expect(find.textContaining('核对授权'), findsOneWidget);
      },
      variant: mac,
    );
  });

  testWidgets('dialog exposes scoped actions and keeps preview behind reveal', (
    tester,
  ) async {
    final client = ScopedToolClient.forAgent(
      _Port(),
      owner: 'local-account',
      agentId: 'agent-1',
      revision: 2,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ScopedToolAccessButton(client: client)),
      ),
    );
    await tester.tap(find.byTooltip('本机文件与工具'));
    await tester.pumpAndSettle();
    expect(find.text('本机文件与工具'), findsOneWidget);
    expect(find.text('每次操作都需要确认。内容只在你选择预览后显示。'), findsOneWidget);
    expect(find.text('显示预览'), findsNothing);
    expect(find.text('刷新最近 24 条'), findsOneWidget);
  });

  testWidgets('only an unexpired READY read receipt can be offered', (
    tester,
  ) async {
    final receipt = AccessReceipt(
      id: 'r1',
      phase: AccessPhase.ACCESS_READY,
      kind: AccessKind.ACCESS_READ,
      target: 'review.txt',
      expires: DateTime.now().millisecondsSinceEpoch ~/ 1000 + 120,
    );
    AccessReceipt? offered;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScopedToolAccessDialog(
            client: ScopedToolClient.forAgent(
              _Port(listReceipt: receipt),
              owner: 'local-account',
              agentId: 'agent-1',
              revision: 2,
            ),
            onAttachReceipt: (value) => offered = value,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('共享此结果'), findsOneWidget);
    await tester.ensureVisible(find.text('共享此结果'));
    await tester.tap(find.text('共享此结果'));
    expect(offered?.id, 'r1');
  });

  testWidgets('expired result does not expose a share action', (tester) async {
    final receipt = AccessReceipt(
      id: 'r1',
      phase: AccessPhase.ACCESS_READY,
      kind: AccessKind.ACCESS_READ,
      target: 'review.txt',
      expires: DateTime.now().millisecondsSinceEpoch ~/ 1000 - 1,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScopedToolAccessDialog(
            client: ScopedToolClient.forAgent(
              _Port(listReceipt: receipt),
              owner: 'local-account',
              agentId: 'agent-1',
              revision: 2,
            ),
            onAttachReceipt: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('共享此结果'), findsNothing);
  });

  testWidgets('prepare then allow sends receipt only for the follow-up', (
    tester,
  ) async {
    final port = _Port();
    final client = ScopedToolClient.forAgent(
      port,
      owner: 'local-account',
      agentId: 'agent-1',
      revision: 2,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ScopedToolAccessButton(client: client)),
      ),
    );
    await tester.tap(find.byTooltip('本机文件与工具'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'memo.md');
    await tester.tap(find.text('准备操作'));
    await tester.pumpAndSettle();
    expect(find.textContaining('待确认'), findsWidgets);
    expect(find.text('允许只读 5 分钟'), findsOneWidget);
    await tester.ensureVisible(find.text('允许只读 5 分钟'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('允许只读 5 分钟'));
    await tester.pumpAndSettle();
    final followUp = port.commands.last.toolAccess;
    expect(followUp.action, AccessAction.ACCESS_ALLOW);
    expect(followUp.receipt, 'r1');
    expect(followUp.target, isEmpty);
    expect(followUp.text, isEmpty);
  });
}
