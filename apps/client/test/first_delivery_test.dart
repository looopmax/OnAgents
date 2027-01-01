import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/main.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'fake_auth.dart';
import 'local_test.dart' show MemoryLink, fixture;

class _Link extends MemoryLink {
  _Link() : super(fixture(null)) {
    snapshot.capabilities.conversations = true;
  }

  final agents = <ChatAgent>[];
  final groups = <ChatGroup>[];
  final writes = <ConversationAction>[];
  final directory = AccountDirectory(ready: true);

  @override
  Future<Reply> request(Command command) async {
    if (!command.hasConversation()) return super.request(command);
    final cmd = command.conversation;
    if (cmd.action != ConversationAction.READ_CHAT) writes.add(cmd.action);
    if (cmd.action == ConversationAction.SAVE_GROUP) {
      groups.add(cmd.group.deepCopy()..revision = 1);
    }
    return Reply(
      version: protocolVersion,
      conversation: ConversationView(
        thread: cmd.thread,
        deviceOnly: true,
        accountDirectory: directory,
        agents: agents,
        groups: groups,
        supportsAccountVisibility: true,
      ).deepCopy(),
    );
  }
}

Future<void> _open(WidgetTester t, _Link link, {double width = 390}) async {
  t.view.physicalSize = Size(width, 730);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(OnAgents(transport: link, auth: FakeAuth()));
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder control) async {
  await t.ensureVisible(control);
  await t.pumpAndSettle();
  await t.tap(control);
  await t.pumpAndSettle();
}

_Link _team() {
  final link = _Link();
  for (var i = 0; i < 2; i++) {
    link.agents.add(
      ChatAgent(
        id: 'a$i',
        member: Member(name: '成员$i', instructions: '核对发布计划'),
        style: 'auto',
        role: '编辑',
      ),
    );
  }
  return link;
}

void main() {
  testWidgets('窄屏选择已有成员后取消建群不写入数据', (t) async {
    final link = _team();
    await _open(t, link, width: 320);
    await _tap(t, find.byTooltip('发起群聊'));
    await _tap(t, find.byKey(const ValueKey('group-candidate-a1')));
    await _tap(t, find.text('取消'));
    expect(link.writes, isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('已有成员建群后手填目标，取消前不触发推理', (t) async {
    final link = _team();
    await _open(t, link, width: 1280);
    await _tap(t, find.byTooltip('发起群聊'));
    await t.enterText(find.widgetWithText(TextField, '为这个群取个名字'), '发布计划');
    await _tap(t, find.byKey(const ValueKey('group-candidate-a1')));
    await _tap(t, find.text('创建'));
    expect(link.groups.single.agentIds, ['a0', 'a1']);
    expect(link.groups.single.lead, 'a0');
    final goal = find.byKey(const ValueKey('goal-objective'));
    expect(goal, findsNothing);
    await _tap(t, find.text('提交目标'));
    expect(t.widget<TextField>(goal).controller!.text, isEmpty);
    await t.enterText(goal, '核对本周上线时间和试用范围');
    await _tap(t, find.text('取消'));
    expect(link.writes, [ConversationAction.SAVE_GROUP]);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
