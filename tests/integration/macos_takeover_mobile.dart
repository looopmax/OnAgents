// Third client. Uses the production foreground ABI through foreground.c.
// The private fixture drives only the barriers, never UI gestures or messages.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/account_link.dart';

import 'account_smoke.dart' show until;
import 'smoke_support.dart' show check;

class Reviewer extends AccountTransport {
  Reviewer(this.process) : frames = StreamIterator(process.stdout);
  final Process process;
  final StreamIterator<List<int>> frames;
  Future<void> tail = Future.value();
  List<int> remainder = [];

  Future<Uint8List> receive(int length) async {
    final data = BytesBuilder(copy: false);
    while (data.length < length) {
      if (remainder.isEmpty) {
        check(
          await frames.moveNext().timeout(const Duration(seconds: 8)),
          'native ABI closed',
        );
        remainder = frames.current;
      }
      final count = remainder.length.clamp(0, length - data.length);
      data.add(remainder.sublist(0, count));
      remainder = remainder.sublist(count);
    }
    return data.takeBytes();
  }

  @override
  Future<void> start() => throw UnsupportedError('already running');

  @override
  Future<Uint8List> exchange(Uint8List command) {
    final pending = tail.then((_) async {
      process.stdin.add(
        (ByteData(4)..setUint32(0, command.length)).buffer.asUint8List(),
      );
      process.stdin.add(command);
      await process.stdin.flush();
      final count = ByteData.sublistView(await receive(4)).getUint32(0);
      check(count <= maxReplyBytes, 'invalid framing');
      return receive(count);
    });
    tail = pending.then<void>((_) {}, onError: (Object _) {});
    return pending;
  }
}

Future<void> main(List<String> args) async {
  final root = Directory(args[0]);
  final profile = jsonDecode(await File(args[1]).readAsString()) as Map;
  check(
    Uri.parse(profile['supabase_url']).host == '127.0.0.1',
    'loopback only',
  );
  final process = await Process.start(args[2], [root.path]);
  final link = Reviewer(process);
  final user = profile['user_id'] as String;
  try {
    link.bindAccount(
      owner: user,
      url: profile['supabase_url'],
      publishable: profile['anon_key'],
      access: () => profile['access_token'],
    );
    final start = (await link.request(Command(version: 3))).snapshot;
    check(
      start.capabilities.accountLink && !start.capabilities.inference,
      'expected control-only peer',
    );
    final phone = ConversationClient(link, user);
    final device = await until<String>('controller ID', () async {
      final roster = (await phone.read('')).accountDirectory;
      return roster.ready && roster.localDeviceId.isNotEmpty
          ? roster.localDeviceId
          : null;
    }, seconds: 85);
    File('${root.path}/controller').writeAsStringSync(device);
    await until<bool>('two real members published by desktop', () async {
      final d = (await phone.read('')).accountDirectory;
      return d.ready &&
              d.devices.length == 1 &&
              d.devices.single.online &&
              d.devices.single.agents.length == 2
          ? true
          : null;
    }, seconds: 85);
    File('${root.path}/published').writeAsStringSync('1');
    const group = 'group/takeover';
    final active = await until<String>(
      'active goal at invited controller',
      () async {
        if (!(await phone.read('')).groups.any((g) => g.id == 'takeover')) {
          return null;
        }
        final view = await phone.read(group, visibleThrough: 0);
        return view.goal.state == GoalState.GOAL_ACTIVE &&
                view.goal.id.isNotEmpty
            ? view.goal.id
            : null;
      },
      seconds: 95,
    );
    File('${root.path}/active').writeAsStringSync(active);
    final done = await until<ConversationView>(
      'group run after window exit',
      () async {
        final view = await phone.read(group, visibleThrough: 0);
        return view.goal.state == GoalState.GOAL_SUCCEEDED &&
                view.goal.editions.isNotEmpty
            ? view
            : null;
      },
      seconds: 105,
    );
    check(
      File('${root.path}/closed').existsSync() &&
          done.goal.id == active &&
          !done.goal.accepted &&
          done.messages.length == 4 &&
          done.messages.last.resultGoalId == active &&
          done.messages.last.resultVersion == 1 &&
          done.goal.editions.single.body == done.messages.last.text,
      'not a unique, finished, pending edition',
    );
    final id = phone.newId();
    final action = ConversationCommand(
      action: ConversationAction.ACCEPT_GOAL,
      thread: group,
      goalId: active,
      goalVersion: 1,
    );
    await phone.request(action, id: id);
    link.pauseSync();
    await link.exchange(Uint8List(0));
    link.resumeSync();
    await link.request(Command(version: 3));
    await until<bool>('mobile reconnected', () async {
      final d = (await phone.read('')).accountDirectory;
      return d.ready &&
              d.localDeviceId == device &&
              d.devices.any((p) => p.online)
          ? true
          : null;
    }, seconds: 80);
    await phone.request(action, id: id);
    await until<bool>('acceptance replicated', () async {
      final v = await phone.read(group, visibleThrough: 0);
      if (!v.goal.accepted ||
          v.messages.length < 5 ||
          v.messages.last.state != ChatState.POSTED) {
        return null;
      }
      check(
        v.messages.length == 5 &&
            v.messages.where((m) => m.resultVersion == 1).length == 1 &&
            v.messages.where((m) => m.text == '已验收第 1 版成果').length == 1,
        'mobile duplicate',
      );
      return true;
    }, seconds: 95);
    File('${root.path}/accepted').writeAsStringSync('1');
    await until<bool>(
      'reopened desktop confirmation',
      () async => File('${root.path}/done').existsSync() ? true : null,
      seconds: 80,
    );
  } finally {
    await link.unbindAccount();
    await link.tail;
    await process.stdin.close();
    await link.frames.cancel();
    check(
      await process.exitCode.timeout(const Duration(seconds: 5)) == 0,
      'mobile adapter stopped',
    );
  }
}
