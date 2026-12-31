import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'package:onagents/workspace/scoped_tool_access.dart';

class _Port implements LocalTransport {
  _Port({this.listReceipt});
  final AccessReceipt? listReceipt;
  final commands = <Command>[];
  @override
  Future<void> start() async {}
  @override
  Future<Reply> request(Command command) async {
    commands.add(command);
    final action = command.toolAccess.action;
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
                  kind: AccessKind.ACCESS_READ,
                  seconds: 300,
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
