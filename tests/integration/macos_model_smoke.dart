// IPC driver for tool/check_macos_model.py. All files and identities are disposable.
import 'dart:convert';
import 'dart:io';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

import 'account_smoke.dart' show until;
import 'smoke_support.dart';

const profiles = {
  'follow': ChatBackend.DEVICE_DEFAULT,
  'local': ChatBackend.DEVICE_GGUF,
  'api': ChatBackend.DEVICE_API,
};

Future<void> main(List<String> args) async {
  final [socket, owner, phase, endpoint, extra] = args;
  final chat = ConversationClient(NativeTransport('', socket), owner);
  final snapshot =
      (phase == 'local' || phase == 'missing'
              ? await waitFor(
                  socket,
                  (r) => r.hasSnapshot() && !r.snapshot.apiDefault,
                  'GGUF default',
                )
              : await waitForFixtureProvider(socket, endpoint))
          .snapshot;
  final missing = phase.startsWith('missing');
  check(snapshot.localModel.engine, 'Host lacks GGUF inference');
  check(
    snapshot.localModel.stage ==
        (missing ? InstallStage.MISSING : InstallStage.READY),
    'unexpected GGUF stage',
  );
  check(snapshot.apiReady, 'compatible API configuration unavailable');

  Future<void> route(String key, bool api) async {
    final view = await chat.read('agent/$key');
    final actual = view.agents.singleWhere((a) => a.id == key);
    check(actual.backend == profiles[key], 'changed member selection: $key');
    check(view.modelOptions.apiDefault == snapshot.apiDefault, 'stale default');
    final recipient = view.facts.recipient;
    check(
      recipient.binding.isNotEmpty &&
          recipient.external == api &&
          recipient.label == (api ? Uri.parse(endpoint).origin : '本机模型'),
      'wrong recipient for $key',
    );
  }

  Future<ChatMessage> ask(String key, String text) async {
    final thread = 'agent/$key';
    final before = (await chat.read(thread)).messages.length;
    await chat.send(thread, text, id: chat.newId());
    return until<ChatMessage>('settled $phase/$key', () async {
      final view = await chat.read(thread);
      if (view.pending != 0 || view.messages.length != before + 2) return null;
      check(view.messages.last.author == key, 'wrong responder for $key');
      return view.messages.last;
    }, seconds: 150);
  }

  Future<void> gguf(String key, int a, int b) async {
    await route(key, false);
    final result = await ask(key, '请只输出 $a 加 $b 的阿拉伯数字结果。');
    check(
      result.state == ChatState.POSTED && result.text.trim() == '${a + b}',
      'unexpected local generation: ${result.state} ${result.text}',
    );
    log('PASS  $phase / $key -> GGUF $a + $b = ${result.text.trim()}');
  }

  Future<void> api(String key, int number) async {
    await route(key, true);
    final result = await ask(key, 'oa-explicit-$number');
    check(
      result.state == ChatState.POSTED && result.text == 'loop · 第 $number 次回复',
      'unexpected API result: ${result.state} ${result.text}',
    );
    log('PASS  $phase / $key -> compatible API request $number');
  }

  Future<void> failure(String key, bool external) async {
    await route(key, external);
    final answer = await ask(key, 'oa-private-$phase');
    check(
      answer.state == ChatState.REPLY_FAILED,
      'failure silently fell back: $phase',
    );
    check(
      !answer.text.contains('oa-private-') &&
          !answer.text.contains('127.0.0.1'),
      'unsafe failure detail',
    );
    stdout.writeln(jsonEncode({'failure': phase, 'message': answer.text}));
  }

  switch (phase) {
    case 'local':
      for (final item in profiles.entries) {
        await chat.request(
          ConversationCommand(
            action: ConversationAction.SAVE_AGENT,
            thread: 'agent/${item.key}',
            agent: ChatAgent(
              id: item.key,
              backend: item.value,
              hiddenFromAccount: true,
              role: '计算员',
              style: 'concise',
              member: Member(
                name: item.key,
                avatar: 1,
                instructions: '按要求只输出数字结果。',
              ),
            ),
          ),
        );
      }
      await gguf('follow', 7, 4);
      await gguf('local', 8, 5);
      await api('api', 1);
      await ok(
        socket,
        command(
          Operation.SAVE_MEMBER,
          member: Member(name: '本机核对', instructions: '只读测试材料。'),
        ),
      );
      final source = File('${File(extra).parent.path}/oa-test-note.txt');
      await source.writeAsString('oa-sensitive-source');
      final task = selected(
        await ok(
          socket,
          command(
            Operation.START,
            text: '仅核对测试材料',
            paths: [source.path],
            expectedRecipient: snapshot.taskRecipient.binding,
          ),
        ),
      );
      check(
        task.row.stage == Stage.WAITING && task.sources.length == 1,
        'source did not enter grant review',
      );
      File(extra).writeAsStringSync(
        jsonEncode({
          'task': task.row.id,
          'revision': task.row.revision,
          'binding': snapshot.taskRecipient.binding,
        }),
      );
    case 'api':
      final old = jsonDecode(await File(extra).readAsString()) as Map;
      check(
        old['binding'] != snapshot.taskRecipient.binding,
        'default recipient not rotated',
      );
      for (final binding in [old['binding'] as String, '']) {
        final reply = await send(
          socket,
          command(
            Operation.APPROVE,
            task: old['task'] as int,
            revision: old['revision'] as int,
            expectedRecipient: binding,
          ),
        );
        check(
          reply.error.contains('接收方') && reply.error.contains('重试'),
          'missing or stale recipient approval did not fail closed',
        );
      }
      check(
        selected(
              await ok(
                socket,
                command(Operation.SYNC, task: old['task'] as int),
              ),
            ).row.stage ==
            Stage.WAITING,
        'unconfirmed input advanced task',
      );
      log('PASS  stale and missing approval rejected before transmission');
      await api('follow', 2);
      await gguf('local', 5, 7);
      await api('api', 3);
    case 'missing':
      await failure('follow', false);
    case 'missing-pinned':
      await failure('local', false);
      await api('api', 4);
    case 'timeout':
    case 'offline':
    case 'limited':
    case 'redirect':
    case 'unauthorized':
      await failure('api', true);
    default:
      throw StateError('unknown test phase');
  }
}
