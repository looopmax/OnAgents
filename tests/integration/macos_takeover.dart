// Isolated macOS Debug kernel only. The real workspace, window and adjacent
// Host are used. Instrument the controller locally without driving global UI.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:onagents/main.dart';
import 'package:onagents/workspace/controller.dart';
import 'package:onagents/workspace/sidebar.dart';
import 'package:onagents/workspace/thread.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';

const _window = MethodChannel('local.takeover.window');
const thread = 'group/takeover';

Future<T> wait<T>(String label, T? Function() probe) async {
  final elapsed = Stopwatch()..start();
  while (elapsed.elapsed.inSeconds < 85) {
    final result = probe();
    if (result != null) return result;
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  throw StateError('Timeout: $label');
}

Iterable<Widget> widgets() {
  final found = <Widget>[];
  void collect(Element item) {
    found.add(item.widget);
    item.visitChildren(collect);
  }

  WidgetsBinding.instance.rootElement!.visitChildren(collect);
  return found;
}

void require(bool condition, String message) {
  if (!condition) throw StateError(message);
}

Future<void> run() async {
  final home = Directory(Platform.environment['HOME']!);
  require(
    home.path.contains('/Library/Containers/local.takeover.test'),
    'foreign HOME',
  );
  final marker = File('${home.path}/takeover.json');
  await wait('temporary session', () => marker.existsSync() ? true : null);
  final args = jsonDecode(marker.readAsStringSync()) as Map;
  final resumed = args['phase'] == 'reopened';
  final reviewer = args['controller'] as String;
  final origin =
      jsonDecode(
            await File(
              '${home.path}/.config/onagents/supabase.json',
            ).readAsString(),
          )
          as Map;
  require(
    Uri.parse(origin['supabase_url'] as String).host == '127.0.0.1',
    'non-loopback fixture',
  );
  final link = applicationTransport()!;
  runApp(OnAgents(transport: link));
  final state = await wait<WorkspaceController>('authenticated workspace', () {
    final side = widgets().whereType<WorkspaceSidebar>().firstOrNull;
    return side?.state.ready == true ? side!.state : null;
  });
  require(state.account.id == args['owner'], 'wrong account');
  if (!resumed) {
    for (final (id, name) in [('writer', '撰稿'), ('review', '核对')]) {
      await state.client.request(
        ConversationCommand(
          action: ConversationAction.SAVE_AGENT,
          thread: 'agent/$id',
          agent: ChatAgent(
            id: id,
            role: '编辑',
            style: 'auto',
            member: Member(name: name, avatar: 2, instructions: '简短回答。'),
          ),
        ),
      );
    }
    await wait(
      'invited controller',
      () =>
          state.ready &&
              state.directoryReady &&
              state.accountDevices.any(
                (d) => d.online && d.id == reviewer && d.agents.isEmpty,
              )
          ? true
          : null,
    );
    await wait(
      'agent publication',
      () => File('${home.path}/published').existsSync() && state.ready
          ? true
          : null,
    );
    require(
      await state.saveGroup(
        ChatGroup(
          id: 'takeover',
          name: '跨端协作',
          agentIds: ['writer', 'review'],
          lead: 'writer',
          controllers: [reviewer],
        ),
      ),
      'group creation failed: ${state.error}',
    );
    await wait('group ready', () => state.canStartGoal ? true : null);
    require(
      await state.startGoal('用两句话介绍观星活动。'),
      'goal start failed: ${state.error}',
    );
    await wait(
      'active in window',
      () => state.goal?.state == GoalState.GOAL_ACTIVE ? true : null,
    );
    final session = state.goal!.id;
    require(session.isNotEmpty, 'goal id absent');
    File('${home.path}/started').writeAsStringSync(session, flush: true);
    await wait(
      'fixture holding first model request',
      () => File('${home.path}/close').existsSync() ? true : null,
    );
    await _window.invokeMethod<void>('close');
    return;
  }
  final goalId = await File('${home.path}/started').readAsString();
  await wait(
    'restored group',
    () => state.book.groups.any((g) => g.id == 'takeover') && state.ready
        ? true
        : null,
  );
  await state.select(thread);
  await wait('original accepted result', () {
    if (!state.ready ||
        state.goal?.accepted != true ||
        state.goal?.id != goalId) {
      return null;
    }
    final result = state.goal!.editions.single;
    final messages = state.book.messages;
    require(
      messages.length == 5 &&
          messages
                  .where(
                    (m) =>
                        m.resultVersion == 1 &&
                        m.resultGoalId == goalId &&
                        m.text == result.body,
                  )
                  .length ==
              1 &&
          messages.where((m) => m.text == '已验收第 1 版成果').length == 1,
      'duplicate or mismatched result',
    );
    final mounted = widgets();
    final visible = mounted.whereType<ThreadPane>().any(
      (p) => identical(p.state, state),
    );
    final status = mounted.whereType<Text>().any(
      (w) => w.data?.contains('第 1 版已验收') == true,
    );
    return visible && status ? true : null;
  });
  await WidgetsBinding.instance.endOfFrame;
  File('${home.path}/verified').writeAsStringSync('1', flush: true);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const MaterialApp(
      home: Scaffold(body: Center(child: Text('本机隔离联测'))),
    ),
  );
  try {
    await run();
  } catch (e, trace) {
    stderr.writeln(
      'takeover failed: ${e.runtimeType} ${e is StateError ? e.message : ''} ${trace.toString().split('\n').first}',
    );
    exit(1);
  }
}
