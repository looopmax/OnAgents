// Called only by check_workspace_upgrade.py with test identities and temporary
// Host homes. The driver compares snapshots without printing their contents.
import 'dart:convert';
import 'dart:io';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

import 'account_smoke.dart' show until;
import 'smoke_support.dart';

const thread = 'group/upgrade';
const goal = '为工作区升级检查保留一条已验收的任务。';

Future<void> seed(ConversationClient chat, String socket) async {
  final initial = await chat.read('');
  if (initial.hasTaskSync()) {
    check(!initial.taskSync.enabled, 'unexpected default consent');
    await chat.request(
      ConversationCommand(
        action: ConversationAction.SET_TASK_SYNC,
        taskSync: initial.taskSync.deepCopy()..enabled = true,
        confirmTaskUpload: true,
      ),
    );
  }
  await ok(
    socket,
    command(
      Operation.SAVE_MEMBER,
      member: Member(name: '编辑', instructions: '请用一句话回复。'),
    ),
  );
  final task = selected(await ok(socket, command(Operation.START, text: goal)));
  final draft = selected(
    await waitFor(
      socket,
      (reply) =>
          reply.snapshot.selected.row.id == task.row.id &&
          reply.snapshot.selected.row.stage == Stage.REVIEW,
      'draft saved',
    ),
  );
  final accepted = selected(
    await ok(
      socket,
      command(
        Operation.ACCEPT,
        task: task.row.id,
        revision: draft.row.revision,
        draft: draft.drafts.last.version,
      ),
    ),
  );
  check(accepted.row.stage == Stage.ACCEPTED, 'missing acceptance');
  for (final name in ['editor', 'writer']) {
    await chat.request(
      ConversationCommand(
        action: ConversationAction.SAVE_AGENT,
        thread: 'agent/$name',
        agent: ChatAgent(
          id: name,
          hiddenFromAccount: true,
          member: Member(
            name: name == 'editor' ? '编辑' : '写作',
            instructions: '整理记录',
          ),
          style: 'auto',
          role: '成员',
        ),
      ),
    );
  }
  await chat.request(
    ConversationCommand(
      action: ConversationAction.SAVE_GROUP,
      thread: thread,
      group: ChatGroup(
        id: 'upgrade',
        name: '演练组',
        agentIds: ['editor', 'writer'],
        lead: 'editor',
      ),
    ),
  );
  await chat.request(
    ConversationCommand(
      action: ConversationAction.START_GOAL,
      thread: thread,
      text: '核对活动安排并汇总。',
    ),
  );
  Future<ChatGoal> done(int version) =>
      until<ChatGoal>('group edition $version', () async {
        final value = (await chat.read(thread)).goal;
        check(value.state != GoalState.GOAL_FAILED, 'group goal failed');
        return value.state == GoalState.GOAL_SUCCEEDED &&
                value.editions.length == version
            ? value
            : null;
      });
  final first = await done(1);
  await chat.request(
    ConversationCommand(
      action: ConversationAction.REVISE_GOAL,
      thread: thread,
      goalId: first.id,
      goalVersion: 1,
      text: '补充排期。',
    ),
  );
  await done(2);
  await chat.request(
    ConversationCommand(
      action: ConversationAction.ACCEPT_GOAL,
      thread: thread,
      goalId: first.id,
      goalVersion: 2,
    ),
  );
  await chat.draft('agent/writer', '保留这条本机草稿。');
}

Future<void> main(List<String> args) async {
  final [socket, owner, mode] = args;
  final chat = ConversationClient(NativeTransport('', socket), owner);
  if (mode == 'seed') await seed(chat, socket);
  final view = await chat.read(thread);
  final task = await ok(socket, command(Operation.SYNC, task: 1));
  final row = selected(task).row;
  check(row.goal == goal && row.stage == Stage.ACCEPTED, 'missing saved task');
  check(
    view.goal.accepted && view.goal.editions.length == 2,
    'missing group versions',
  );
  check(
    view.agents.length == 2 && view.agents.every((e) => e.hiddenFromAccount),
    'changed visibility',
  );
  final draft = (await chat.read('agent/writer')).draft;
  check(draft == '保留这条本机草稿。', 'draft lost');
  String bytes(List<int> data) => base64Encode(data);
  final snapshot = task.snapshot;
  check(snapshot.device.id.isNotEmpty, 'missing device');
  final record = <String, dynamic>{
    'device': snapshot.device.id,
    'task': bytes(selected(task).writeToBuffer()),
    'session': bytes(snapshot.session.writeToBuffer()),
    'goal': bytes(view.goal.writeToBuffer()),
    'messages': view.messages.map((m) => bytes(m.writeToBuffer())).toList(),
    'draft': draft,
    'agents': view.agents.map((a) => bytes(a.writeToBuffer())).toList(),
    'consent': view.hasTaskSync() ? bytes(view.taskSync.writeToBuffer()) : null,
    'enabled': view.taskSync.enabled,
    'device_only': view.taskSync.deviceOnly && snapshot.capabilities.deviceOnly,
  };
  stdout.writeln('SNAPSHOT ${jsonEncode(record)}');
}
