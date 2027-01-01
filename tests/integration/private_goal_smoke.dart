// From tests/integration: dart run private_goal_smoke.dart ../../target/debug/onagents-host
// Uses a disposable signed-in Host and loopback SSE provider, never a real account.
import 'dart:io';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

import 'cluster_driver.dart';
import 'smoke_support.dart';

const _thread = 'agent/writer';

Future<void> main(List<String> args) async {
  final process = await Process.start(
    'python3',
    ['-B', 'account_cluster.py', File(args.single).absolute.path],
    environment: {'ONAGENTS_TEST_SINGLE_DESKTOP': '1', 'TMPDIR': '/tmp'},
  );
  final cluster = ClusterDriver(process);
  await cluster.run((config) async {
    final owner = (config['owners'] as Map)['B'] as String;
    final socket = (config['sockets'] as Map)['B'] as String;
    final client = ConversationClient(NativeTransport('', socket), owner);
    await client.request(
      ConversationCommand(
        action: ConversationAction.SAVE_AGENT,
        thread: _thread,
        agent: ChatAgent(
          id: 'writer',
          role: '编辑',
          style: 'auto',
          hiddenFromAccount: true,
          member: Member(name: '编辑', avatar: 2, instructions: '仅供本机使用的指令'),
        ),
      ),
    );
    Future<ChatGoal> deliver(ConversationCommand op) async {
      final started = await client.request(op);
      check(
        started.groups.isEmpty && started.goal.steps.length == 1,
        'expected one private step',
      );
      for (var i = 0; i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        final view = await client.read(_thread);
        check(
          view.groups.isEmpty && view.goal.id == started.goal.id,
          'changed private thread',
        );
        if (view.goal.state == GoalState.GOAL_ACTIVE) continue;
        check(
          view.goal.state == GoalState.GOAL_SUCCEEDED &&
              view.goal.editions.last.body.isNotEmpty,
          'delivery failed: ${view.goal.error}',
        );
        check(
          view.messages.last.resultGoalId == view.goal.id &&
              view.messages.last.resultVersion == view.goal.editions.length,
          'missing message link',
        );
        return view.goal;
      }
      throw StateError('private goal did not finish');
    }

    final original = await deliver(
      ConversationCommand(
        action: ConversationAction.START_GOAL,
        thread: _thread,
        text: '核对来源',
      ),
    );
    final revised = await deliver(
      ConversationCommand(
        action: ConversationAction.REVISE_GOAL,
        thread: _thread,
        goalId: original.id,
        goalVersion: 1,
        text: '精简',
      ),
    );
    check(revised.editions.length == 2, 'missing edition');
    final checked = await deliver(
      ConversationCommand(
        action: ConversationAction.START_GOAL,
        thread: _thread,
        text: '【重新核查 ${original.id} 第 2 版】\n核实时间',
      ),
    );
    final accepted = await client.request(
      ConversationCommand(
        action: ConversationAction.ACCEPT_GOAL,
        thread: _thread,
        goalId: checked.id,
        goalVersion: 1,
      ),
    );
    check(
      accepted.goal.accepted && accepted.groups.isEmpty,
      'acceptance failed',
    );
    await cluster.request({'action': 'restart', 'host': 'B'});
    final restored = await client.read(_thread);
    check(
      restored.groups.isEmpty &&
          restored.goal.id == checked.id &&
          restored.goal.accepted,
      'lost acceptance on restart',
    );
    final history = await client.request(
      ConversationCommand(
        action: ConversationAction.READ_CHAT,
        thread: _thread,
        goalId: original.id,
        visibleThrough: 0,
      ),
    );
    check(
      history.goal.editions.last.body == revised.editions.last.body,
      'wrong historical edition',
    );
    check(
      await cluster.request({'action': 'inferences', 'host': 'B'}) == 3,
      'duplicate inference',
    );
    log(
      'private goal, revision, recheck, acceptance, restart and history passed with 3 model requests and no groups',
    );
  });
}
