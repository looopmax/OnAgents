// Run from tests/integration via dart run account_smoke.dart <onagents-host>.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

import 'smoke_support.dart';

Future<T> until<T>(
  String label,
  Future<T?> Function() attempt, {
  int seconds = 50,
}) async {
  final limit = DateTime.now().add(Duration(seconds: seconds));
  do {
    final value = await attempt();
    if (value != null) return value;
    await Future<void>.delayed(const Duration(milliseconds: 350));
  } while (DateTime.now().isBefore(limit));
  throw TimeoutException('Waiting for $label');
}

Future<ChatAgent> save(
  ConversationClient client,
  String name, {
  int revision = 0,
}) async {
  // Identical local IDs on different devices must never shadow one another.
  final view = await client.request(
    ConversationCommand(
      action: ConversationAction.SAVE_AGENT,
      thread: 'agent/writer',
      agent: ChatAgent(
        id: 'writer',
        revision: revision,
        role: '编辑',
        style: 'auto',
        member: Member(name: name, avatar: 2, instructions: '仅供本机使用的指令'),
      ),
    ),
  );
  return view.agents.single;
}

Future<AccountDirectory> roster(ConversationClient c) async =>
    (await c.read('')).accountDirectory;

Future<AccountAgent> findAgent(ConversationClient c, String label) =>
    until<AccountAgent>('account Agent $label', () async {
      final directory = await roster(c);
      final matches = directory.devices
          .expand((d) => d.agents)
          .where((a) => a.name == label);
      if (matches.isEmpty) return null;
      check(
        directory.devices.length == 1 && directory.ready,
        'unrelated account in directory',
      );
      final peer = directory.devices.single;
      check(
        peer.online && peer.id != directory.localDeviceId,
        'missing online device or self displayed',
      );
      final agent = matches.single;
      check(
        agent.deviceId == peer.id && agent.id.isNotEmpty,
        'unstable directory route',
      );
      check(!directory.toString().contains('仅供本机使用'), 'private prompt leaked');
      return agent;
    });

Future<void> main(List<String> args) async {
  final process = await Process.start('python3', [
    '-B',
    'account_cluster.py',
    File(args.single).absolute.path,
  ]);
  final stderrPump = process.stderr
      .transform(utf8.decoder)
      .listen(stderr.write);
  final input = StreamIterator(
    process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
  );
  Future<dynamic> response() async {
    check(
      await input.moveNext().timeout(const Duration(seconds: 30)),
      'fixture stopped',
    );
    return jsonDecode(input.current);
  }

  Future<dynamic> control(Map<String, dynamic> request) async {
    process.stdin.writeln(jsonEncode(request));
    return response();
  }

  try {
    final config = await response() as Map;
    final sockets = (config['sockets'] as Map).cast<String, String>();
    final owners = (config['owners'] as Map).cast<String, String>();
    ConversationClient client(String n, {String? owner}) => ConversationClient(
      NativeTransport('', sockets[n]!),
      owner ?? owners[n]!,
    );
    final a = client('A'), b = client('B'), c = client('C');
    await Future.wait([save(a, '同名编辑'), save(b, '同名编辑'), save(c, '其他用户')]);
    final both = await Future.wait([
      findAgent(a, '同名编辑'),
      findAgent(b, '同名编辑'),
    ]);
    final atB = both.first, atA = both.last;
    check(
      atB.id != atA.id && atB.deviceId != atA.deviceId,
      'reused device or Agent identity',
    );
    final outsider = await roster(c);
    check(
      outsider.ready && outsider.devices.isEmpty,
      'other user saw a shared device',
    );
    log(
      'PASS  3 Host processes, 2 independent sessions of one GitHub fixture user, isolated third account, identical names',
    );
    await save(b, '远端编辑', revision: 1);
    final renamed = await findAgent(a, '远端编辑');
    check(
      renamed.id == atB.id && renamed.deviceId == atB.deviceId,
      'renaming changed the destination',
    );
    log('PASS  renamed Agent preserved device and account Agent IDs');
    final remote = 'remote/${atB.id}';
    final opened = await a.read(remote);
    check(opened.remoteAgent.name == renamed.name, 'missing remote profile');
    if (Platform.environment['ONAGENTS_TEST_GGUF']?.isNotEmpty ?? false) {
      await a.send(remote, '请用一句话说明月亮为什么会发光。', id: a.newId());
      final reply = await until<ChatMessage>(
        'local GGUF inference on B',
        () async {
          final current = await a.read(remote);
          return current.pending == 0 ? current.messages.last : null;
        },
        seconds: 150,
      );
      check(
        reply.state == ChatState.POSTED &&
            reply.text.trim().isNotEmpty &&
            reply.author == remote,
        'GGUF did not produce an answer ${reply.text}',
      );
      check(
        await control({'action': 'inferences'}) == 0,
        'unexpected HTTP inference',
      );
      log('PASS  real remote GGUF on B → A  ${reply.text}');
      return;
    }
    const question = '仅在私聊里讨论的暗号是松果。';
    final firstId = a.newId();
    final pending = await a.send(remote, question, id: firstId);
    check(
      pending.pending != 0 &&
          pending.messages.length == 2 &&
          pending.messages.last.state == ChatState.REMOTE_PENDING,
      'missing remote placeholder',
    );
    final retry = await a.send(remote, question, id: firstId);
    check(retry.messages.length == 2, 'duplicate send appended');
    Future<ConversationView> answered(int n) async {
      final view = await until<ConversationView>('reply from B', () async {
        final view = await a.read(remote);
        return view.pending == 0 ? view : null;
      }, seconds: 70);
      check(
        view.messages.length == n * 2 &&
            view.messages.last.state == ChatState.POSTED &&
            view.messages.last.text == 'B · 第 $n 次回复',
        'wrong remote result ${view.messages.last}',
      );
      return view;
    }

    await answered(1);
    const kind = 'agent-chat-v1';
    check(
      await control({'action': 'count', 'kind': kind}) == 2,
      'wrong relay count',
    );
    await control({'action': 'replay', 'kind': kind});
    await a.send(remote, '请记住刚才的暗号。', id: a.newId());
    await answered(2);
    check(await control({'action': 'inferences'}) == 2, 'duplicate inference');
    final inputTexts = (await control({'action': 'texts'}) as List).join(' ');
    check(
      inputTexts.contains('松果') && inputTexts.contains('第 1 次回复'),
      'remote context missing',
    );
    check(
      !(await c.read('')).toString().contains('松果'),
      'private chat crossed accounts',
    );
    log(
      'PASS  two remote turns on B, retry and replay safe, A has no model, conversation context preserved',
    );
    await control({'action': 'hold'});
    final slow = await a.send(remote, '应停下的任务', id: a.newId());
    await until<bool>(
      'model started',
      () async => await control({'action': 'inferences'}) == 3 ? true : null,
    );
    final stopped = await a.request(
      ConversationCommand(
        action: ConversationAction.CANCEL_REPLY,
        thread: remote,
        pending: slow.pending,
      ),
    );
    check(
      stopped.pending == 0 &&
          stopped.messages.last.state == ChatState.REPLY_STOPPED,
      'stop lost',
    );
    await a.send(remote, '新的问题', id: a.newId());
    final afterStop = await answered(4);
    check(
      afterStop.messages[5].state == ChatState.REPLY_STOPPED,
      'late answer overwrote stop',
    );
    await control({'action': 'release'});
    check(
      !(await control({'action': 'texts'}) as List).join().contains('应停下的任务'),
      'cancelled turn leaked to history',
    );
    log(
      'PASS  cancelled running model on B, followed by a new reply before the cancelled stream was released',
    );
    await control({'action': 'restart', 'host': 'B'});
    await findAgent(b, '同名编辑');
    await a.send(remote, '重启后的新消息', id: a.newId());
    await answered(5);
    check(
      (await control({'action': 'texts'}) as List).join().contains('松果'),
      'restart lost private history',
    );
    log('PASS  Host B recovered earlier turns after SIGKILL and restart');
    await control({'action': 'switch', 'other': true});
    var rejected = false;
    try {
      await b.read('');
    } on ChatFailure {
      rejected = true;
    }
    check(rejected, 'old account could still read the workspace');
    final otherB = client('B', owner: owners['C']);
    check(
      (await otherB.read('')).agents.isEmpty,
      'local profile crossed accounts',
    );
    await findAgent(otherB, '其他用户');
    await control({'action': 'switch', 'other': false});
    await findAgent(b, '同名编辑');
    check(
      (await b.read('')).agents.single.member.name == '远端编辑',
      'restoring B lost its original profile',
    );
    log(
      'PASS  hot account switch invalidates old access and restores the right directory',
    );
    check(
      await control({'action': 'revoke', 'device': atB.deviceId}) == true,
      'unknown device',
    );
    await until<bool>('revocation', () async {
      final view = await roster(a);
      return view.ready && view.devices.isEmpty ? true : null;
    });
    rejected = false;
    try {
      await a.send(remote, '不应发出', id: a.newId());
    } on ChatFailure {
      rejected = true;
    }
    check(
      rejected && (await a.read(remote)).messages.length == 10,
      'revoked route sent or lost history',
    );
    log(
      'PASS  removing a device hides its profiles and blocks new sends while preserving history',
    );
  } finally {
    await process.stdin.close();
    await input.cancel();
    final code = await process.exitCode.timeout(const Duration(seconds: 20));
    await stderrPump.cancel();
    check(code == 0, 'cluster exited with $code');
  }
}
