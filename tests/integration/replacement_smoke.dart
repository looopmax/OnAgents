// From tests/integration: dart run replacement_smoke.dart /absolute/path/to/onagents-host
// A, B and C are already enrolled. D is a clean replacement for B, never a
// copy of B's database, device certificate or credentials.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

import 'account_smoke.dart' show save, roster, until;
import 'smoke_support.dart';

const cluster = r'''
from pathlib import Path
from contextlib import ExitStack, closing
import json, sqlite3, sys, tempfile, time
from account_audit import AccountAudit
from account_fixture import AccountFixture
from inference_fixture import InferenceFixture
from check_workspace_upgrade import launch, directory

audit = AccountAudit()
audit.protect('private prompt', '松果')
audit.protect('instructions', '仅供本机使用')
with tempfile.TemporaryDirectory(prefix='oa-replace-') as tmp, AccountFixture(audit) as account, InferenceFixture() as models, ExitStack() as stack:
    homes = {k: Path(tmp)/k for k in 'ABCD'}
    sockets = {k: str(directory(h)/'host.sock') for k,h in homes.items()}
    children = {}
    def start(key):
        home = homes[key]
        session = account.sign_in(home, 'shared')
        owner = json.loads(session.read_text())['user_id']
        models.configure(home, key)
        child = stack.enter_context(launch(Path(sys.argv[1]), home))
        children[key] = child
        limit = time.monotonic() + 25
        while not Path(sockets[key]).is_socket():
            if child.poll() is not None or time.monotonic() >= limit:
                raise RuntimeError('isolated Host failed to start: ' + key)
            time.sleep(.05)
        return owner
    owners = {start(k) for k in 'ABC'}
    assert len(owners)==1
    owner = owners.pop()
    print(json.dumps(dict(sockets=sockets,owner=owner)),flush=True)
    for line in sys.stdin:
        op = json.loads(line)
        if op['action'] == 'stop':
            children['B'].kill()
            children['B'].wait(timeout=10)
            Path(sockets['B']).unlink(missing_ok=True)
            result = True
        elif op['action'] == 'revoke':
            result = account.revoke('shared',op['device'])
        elif op['action'] == 'resume':
            # A fresh synthetic sign-in on the revoked installation must not
            # recreate its revoked row. The original certificate stays put.
            result = start('B') == owner
        elif op['action'] == 'replace':
            result = start('D') == owner
        elif op['action'] == 'sample':
            with closing(sqlite3.connect((directory(homes['A'])/'conversations.sqlite3').as_uri()+'?mode=ro',uri=True)) as db:
                queue=db.execute("select count(*) from chat_outbox where kind='agent-chat-v1'").fetchone()[0]
            result=dict(rejected=account.revocation_observed.is_set(),queue=queue,
                        calls={k:models.count(k) for k in 'ABCD'},rows=account.task_rows(),
                        private=any('松果' in t for t in models.last_texts('D')),
                        violations=audit.report()['violations'])
        else:
            raise ValueError('unexpected fixture action')
        print(json.dumps(result),flush=True)
''';

Future<void> main(List<String> args) async {
  final service = await Process.start(
    'python3',
    ['-B', '-u', '-c', cluster, File(args.single).absolute.path],
    environment: {
      'PATH': Platform.environment['PATH']!,
      'TMPDIR': '/private/tmp',
      'HOME': '/private/tmp',
      'NO_PROXY': '127.0.0.1,localhost',
      'no_proxy': '127.0.0.1,localhost',
    },
    includeParentEnvironment: false,
  );
  final errors = service.stderr.listen(stderr.add);
  final input = StreamIterator(
    service.stdout.transform(utf8.decoder).transform(const LineSplitter()),
  );
  Future<dynamic> control([String? action, String? device]) async {
    if (action != null) {
      service.stdin.writeln(jsonEncode({'action': action, 'device': device}));
    }
    check(
      await input.moveNext().timeout(const Duration(seconds: 45)),
      'fixture stopped',
    );
    return jsonDecode(input.current);
  }

  try {
    final config = await control() as Map;
    ConversationClient client(String key) => ConversationClient(
      NativeTransport('', config['sockets'][key]),
      config['owner'],
    );
    final a = client('A'), b = client('B'), c = client('C'), d = client('D');

    Future<AccountDevice> device(
      ConversationClient viewer,
      String id, {
      bool online = true,
    }) => until<AccountDevice>('directory online=$online', () async {
      final dir = await roster(viewer);
      return dir.ready
          ? dir.devices
                .where(
                  (p) =>
                      p.id == id && p.online == online && p.agents.length == 1,
                )
                .firstOrNull
          : null;
    }, seconds: 85);

    Future<String> setup(ConversationClient host, String name) async {
      final profile = (await host.transport.request(
        command(Operation.SYNC),
      )).snapshot.device;
      final reply = await host.transport.request(
        command(Operation.RENAME_DEVICE, revision: profile.revision, text: name)
          ..deviceId = profile.id,
      );
      check(
        reply.error.isEmpty && reply.snapshot.device.name == name,
        'isolated rename failed',
      );
      await save(host, name);
      return until<String>('local enrollment', () async {
        final dir = await roster(host);
        return dir.ready && dir.localDeviceId.isNotEmpty
            ? dir.localDeviceId
            : null;
      });
    }

    Future<void> turn(
      String thread,
      String text,
      String target,
      int number,
    ) async {
      final n = (await a.read(thread)).messages.length;
      await a.send(thread, text, id: a.newId());
      final view = await until<ConversationView>(
        'reply $target/$number',
        () async {
          final v = await a.read(thread);
          return v.pending == 0 && v.messages.length == n + 2 ? v : null;
        },
        seconds: 65,
      );
      check(
        view.messages.last.state == ChatState.POSTED &&
            view.messages.last.text == '$target · 第 $number 次回复',
        'bad reply from $target',
      );
    }

    const alias = '同名工作站';
    final aid = await setup(a, '调度机');
    final bid = await setup(b, alias);
    final cid = await setup(c, '保留机');
    final old = await device(a, bid), survivor = await device(a, cid);
    final remote = 'remote/${old.agents.single.id}',
        live = 'remote/${survivor.agents.single.id}';
    final upstream = 'remote/${(await device(b, aid)).agents.single.id}';
    await turn(remote, '旧设备已确认的松果。', 'B', 1);
    await turn(live, '保留设备首次处理。', 'C', 1);
    log('PASS  A reached both B and C before revocation');

    check(await control('stop') == true, 'failed to stop B');
    await device(a, bid, online: false);
    final elapsed = Stopwatch()..start();
    await a.send(remote, '积压在旧身份的松果。', id: a.newId());
    check((await control('sample'))['queue'] == 1, 'offline turn not queued');
    check(await control('revoke', bid) == true, 'device not revoked');
    await until<bool>('fresh A and C exclude B', () async {
      for (final (client, other) in [(a, cid), (c, aid)]) {
        final dir = await roster(client);
        if (!dir.ready ||
            dir.devices.length != 1 ||
            dir.devices.single.id != other) {
          return null;
        }
      }
      return true;
    });
    await turn(live, '撤销另一台设备后继续。', 'C', 2);
    check(await control('resume') == true, 'new login failed');
    await until<bool>(
      'revoked certificate denied even with fresh session',
      () async => (await control('sample'))['rejected'] == true ? true : null,
      seconds: 75,
    );
    Future<void> blocked(ConversationClient client, String thread) async {
      try {
        await client.send(thread, '撤销后拒绝投递。', id: client.newId());
      } on ChatFailure {
        return;
      }
      throw StateError('revoked route accepted a new message');
    }

    await blocked(b, upstream);
    await blocked(a, remote);
    final history = await a.read(remote);
    check(
      history.messages.length == 4 &&
          history.pending != 0 &&
          history.messages[1].text == 'B · 第 1 次回复' &&
          (await control('sample'))['queue'] == 1,
      'old offline turn did not remain quarantined before its deadline',
    );
    log(
      'PASS  old certificate denied after fresh sign-in, both stale directions blocked, C still replied',
    );

    check(await control('replace') == true, 'replacement did not sign in');
    final did = await setup(d, alias);
    final replacement = await device(a, did);
    final peer = await device(c, did);
    final fresh = 'remote/${replacement.agents.single.id}';
    check(
      did != bid &&
          replacement.hostId.length == 64 &&
          old.hostId.length == 64 &&
          old.hostId != replacement.hostId &&
          old.name == replacement.name &&
          old.agents.single.name == replacement.agents.single.name &&
          replacement.agents.single.deviceId == did &&
          remote != fresh &&
          peer.hostId == replacement.hostId &&
          peer.agents.single.id == replacement.agents.single.id,
      'same-name replacement reused an old address or split the directory',
    );
    check(
      (await a.read(fresh)).messages.isEmpty &&
          (await d.read('agent/writer')).messages.isEmpty,
      'replacement inherited old history',
    );
    await blocked(a, remote);
    await turn(fresh, '新身份单独确认的消息。', 'D', 1);
    await turn(live, '换机后保留设备仍可用。', 'C', 3);
    check(
      (await control('sample'))['queue'] == 1 &&
          elapsed.elapsed.inSeconds < 300,
      'replacement did not overlap the original live queue',
    );
    log(
      'PASS  new identity handled its own turn while the old turn remained quarantined',
    );
    final oldView = await until<ConversationView>(
      'original five-minute queue deadline',
      () async {
        final view = await a.read(remote);
        return view.pending == 0 && (await control('sample'))['queue'] == 0
            ? view
            : null;
      },
      seconds: 335,
    );
    check(
      elapsed.elapsed.inSeconds >= 299 && elapsed.elapsed.inSeconds < 340,
      'deadline reset or retired before original TTL',
    );
    log('PASS  old queue retired after ${elapsed.elapsed.inSeconds} seconds');
    final audit = await control('sample') as Map;
    check(
      oldView.messages.length == history.messages.length &&
          oldView.messages.last.state == ChatState.REPLY_FAILED &&
          oldView.messages[1].text == history.messages[1].text,
      'replacement rewrote the original thread',
    );
    check(
      audit['calls']['B'] == 1 &&
          audit['calls']['C'] == 3 &&
          audit['calls']['D'] == 1 &&
          audit['calls']['A'] == 0 &&
          audit['queue'] == 0 &&
          audit['rows'] == 0 &&
          audit['private'] == false &&
          (audit['violations'] as List).isEmpty,
      'old work executed, leaked or crossed the new routing boundary',
    );
    log(
      'PASS  same-name replacement issued a distinct device, certificate and agent route; B=1 C=3 D=1 queued=0',
    );
  } finally {
    await service.stdin.close();
    await input.cancel();
    final exit = await service.exitCode.timeout(const Duration(seconds: 20));
    await errors.cancel();
    check(exit == 0, 'fixture exited with $exit');
  }
}
