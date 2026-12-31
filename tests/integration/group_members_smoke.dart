// Run from tests/integration with dart run group_members_smoke.dart HOST.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

import 'account_smoke.dart' show save, findAgent, until;
import 'smoke_support.dart' show check, log;

const thread = 'group/membership';

Future<void> rejected(String label, Future<void> Function() action) async {
  try {
    await action();
  } on ChatFailure {
    return;
  }
  throw StateError('$label unexpectedly succeeded');
}

Future<void> main(List<String> args) async {
  final cluster = await Process.start(
    'python3',
    ['-B', 'account_cluster.py', File(args.single).absolute.path],
    environment: {'ONAGENTS_TEST_GROUP_MEMBERS': '1'},
    includeParentEnvironment: false,
  );
  final errors = cluster.stderr.listen(stderr.add);
  final input = StreamIterator(
    cluster.stdout.transform(utf8.decoder).transform(const LineSplitter()),
  );
  Future<dynamic> response() async {
    check(
      await input.moveNext().timeout(const Duration(seconds: 35)),
      'cluster stopped',
    );
    return jsonDecode(input.current);
  }

  Future<void> power(String action) async {
    cluster.stdin.writeln(jsonEncode({'action': action, 'host': 'B'}));
    check(await response() == true, 'B $action failed');
  }

  try {
    final config = await response() as Map;
    ConversationClient client(String key) => ConversationClient(
      NativeTransport('', config['sockets'][key] as String),
      config['owners'][key] as String,
    );
    final a = client('A'), b = client('B'), c = client('C');
    await save(a, '主编');
    final atA = await findAgent(b, '主编');
    await save(b, '校对');
    final atB = await findAgent(a, '校对');
    final remoteA = 'remote/${atA.id}', remoteB = 'remote/${atB.id}';

    Future<void> edit(
      ConversationClient owner,
      int revision,
      List<String> ids,
      String lead,
    ) async {
      await owner.request(
        ConversationCommand(
          action: ConversationAction.SAVE_GROUP,
          thread: thread,
          group: ChatGroup(
            id: 'membership',
            name: '编辑室',
            revision: revision,
            agentIds: ids,
            lead: lead,
          ),
        ),
      );
    }

    Future<void> transfer(
      ConversationClient owner,
      int revision,
      String target,
    ) async {
      await owner.request(
        ConversationCommand(
          action: ConversationAction.TRANSFER_GROUP,
          thread: thread,
          groupRevision: revision,
          target: target,
        ),
      );
    }

    Future<ConversationView> replica(
      ConversationClient peer,
      int version,
      String home,
      List<String> history, {
      bool archived = false,
    }) => until<ConversationView>(
      'v$version on $home, archived=$archived',
      () async {
        if (!(await peer.read('')).groups.any((g) => g.id == 'membership')) {
          return null;
        }
        final view = await peer.read(thread);
        final group = view.groups.single;
        if (group.revision != version ||
            group.homeDeviceId != home ||
            group.archived != archived ||
            view.pending != 0 ||
            view.messages.length < history.length) {
          return null;
        }
        check(
          jsonEncode(view.messages.map((m) => m.text).toList()) ==
              jsonEncode(history),
          'unexpected transcript at v$version',
        );
        return view;
      },
      seconds: 90,
    );

    const before = '加入之前', joined = '加入之后', queued = '离线补收', private = '移除之后';
    await edit(a, 0, ['writer'], 'writer');
    await a.send(thread, before, id: a.newId());
    await edit(a, 1, ['writer', remoteB], remoteB);
    await a.send(thread, joined, id: a.newId());
    final invite = await replica(b, 2, atA.deviceId, [joined]);
    check(invite.groups.single.lead == 'writer', 'wrong initial lead');
    await rejected('stale edit', () => edit(a, 1, ['writer'], 'writer'));
    await rejected('guest edit', () => edit(b, 2, ['writer'], 'writer'));
    await edit(a, 2, ['writer', remoteB], 'writer');
    final changed = await replica(b, 3, atA.deviceId, [joined]);
    check(changed.groups.single.lead == remoteA, 'lead change missing');
    log(
      'PASS  addition excluded earlier history, stale and guest edits rejected, new lead mirrored',
    );
    await rejected('stale transfer', () => transfer(a, 2, atB.deviceId));
    await transfer(a, 3, atB.deviceId);
    await replica(a, 4, atB.deviceId, [before, joined]);
    await replica(b, 4, atB.deviceId, [joined]);
    await transfer(b, 4, atA.deviceId);
    await replica(a, 5, atA.deviceId, [before, joined]);
    await replica(b, 5, atA.deviceId, [joined]);
    log(
      'PASS  scheduling ownership transferred both ways, prior history scoped by membership',
    );

    await power('offline');
    await a.send(thread, queued, id: a.newId());
    await power('online');
    await replica(b, 5, atA.deviceId, [joined, queued]);
    log('PASS  offline member recovered exactly the eligible transcript');
    await power('offline');
    await edit(a, 5, ['writer'], 'writer');
    await a.send(thread, private, id: a.newId());
    await power('online');
    // Removal archives the last visible profile on B. Only A sees v6.
    await replica(b, 5, atA.deviceId, [joined, queued], archived: true);
    await rejected('removed post', () => b.send(thread, '越权发言', id: b.newId()));
    await replica(a, 6, atA.deviceId, [before, joined, queued, private]);
    check(
      (await c.read('')).groups.isEmpty,
      'unrelated account received group',
    );
    log(
      'PASS  removed member retained only delivered history and could not post, other account isolated',
    );
    const resumed = '再次加入后';
    await edit(a, 6, ['writer', remoteB], 'writer');
    await a.send(thread, resumed, id: a.newId());
    await replica(b, 7, atA.deviceId, [joined, queued, resumed]);
    await replica(a, 7, atA.deviceId, [
      before,
      joined,
      queued,
      private,
      resumed,
    ]);
    log('PASS  rejoining did not backfill messages from the excluded interval');
  } finally {
    await cluster.stdin.close();
    await input.cancel();
    final code = await cluster.exitCode.timeout(const Duration(seconds: 20));
    await errors.cancel();
    check(code == 0, 'cluster exited with $code');
  }
}
