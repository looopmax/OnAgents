// A real-clock, opt-in test. Only the disposable Auth issuer and loopback
// inference are simulated. Each sample is aggregate data from our children.
part of 'account_smoke.dart';

Future<void> exerciseSoak(
  ConversationClient a,
  ConversationClient b,
  ConversationClient c,
  AccountAgent atA,
  AccountAgent atB,
  Future<dynamic> Function(Map<String, dynamic>) control,
  int seconds,
) async {
  final clock = Stopwatch()..start();
  var rounds = 0;
  var interruptions = 0;
  final turnTimes = <int>[];
  final samples = <Map>[];
  const hosts = ['A', 'B', 'C'];
  const counters = [
    'rss_kib',
    'fds',
    'sockets',
    'threads',
    'retained',
    'waiting',
    'incoming',
    'outbox',
  ];
  final ab = 'remote/${atB.id}', ba = 'remote/${atA.id}';
  Future<void> turn(
    ConversationClient client,
    String thread,
    String receiver,
  ) async {
    final timer = Stopwatch()..start();
    final id = client.newId();
    final prompt = '松果 #$rounds';
    await client.send(thread, prompt, id: id);
    // Delivery retries must resolve to the very same owner-local receipt.
    await client.send(thread, prompt, id: id);
    final view = await until<ConversationView>(
      'turn $rounds at $receiver',
      () async {
        final page = await client.read(thread);
        return page.pending == 0 && page.messages.length >= 2 ? page : null;
      },
      seconds: 90,
    );
    final count = view.messages.length;
    final response = view.messages.last;
    check(
      view.messages[count - 2].text == prompt &&
          response.state == ChatState.POSTED &&
          response.author == thread &&
          response.text == '$receiver · 第 $rounds 次回复',
      'wrong peer, stale, lost or repeated turn on $receiver',
    );
    turnTimes.add(timer.elapsedMilliseconds);
  }

  Future<void> collect() async {
    final sample = await until<Map>('drained outboxes', () async {
      final current = await control({'action': 'sample'}) as Map;
      for (final host in hosts) {
        final values = current[host] as Map;
        if (['outbox', 'incoming', 'waiting'].any((key) => values[key] != 0)) {
          return null;
        }
        check(
          (values['retained'] as int) <= 8,
          'old incoming bodies retained on $host',
        );
      }
      return current;
    }, seconds: 30);
    samples.add(sample);
    for (final host in hosts) {
      final requests = await control({'action': 'inferences', 'host': host});
      check(
        requests == (host == 'C' ? 0 : rounds),
        'duplicate or unauthorized inference on $host',
      );
    }
    final other = await roster(c);
    check(
      other.ready && other.devices.isEmpty,
      'cross-account roster exposure',
    );
    final audit = await control({'action': 'account_audit'}) as Map;
    check(
      audit['rows'] == 0 && (audit['violations'] as List).isEmpty,
      'local-only data in account traffic',
    );
    log(
      'SAMPLE ${jsonEncode({'elapsed_s': clock.elapsed.inSeconds, 'rounds': rounds, 'turns': rounds * 2, 'restarts': interruptions, ...sample})}',
    );
  }

  Future<void> round() async {
    rounds++;
    await Future.wait([turn(a, ab, 'B'), turn(b, ba, 'A')]);
    await collect();
  }

  await round();
  // Interrupt only the agent directory. Previously cached names must never
  // become sufficient to authorize a new private message or group invitation.
  await exerciseDirectoryPause(a, b, atB, control);
  var nextRestart = seconds < 300 ? 0 : 120;
  var nextPause = 900;
  do {
    if (clock.elapsed.inSeconds >= nextRestart) {
      // Leave Host A and unrelated C running throughout, kill B only after
      // observing drained queues, then reopen its original persistent home.
      final last = (await b.read(ba)).messages.last;
      await control({'action': 'restart', 'host': 'B'});
      final remote = await findAgent(b, '同名编辑');
      check(
        remote.id == atA.id && (await b.read(ba)).messages.last == last,
        'restart changed identity or last reply',
      );
      interruptions++;
      nextRestart += 600;
    }
    if (clock.elapsed.inSeconds >= nextPause) {
      await exerciseDirectoryPause(a, b, atB, control);
      nextPause += 900;
    }
    final timer = Stopwatch()..start();
    await round();
    final cadence = seconds < 300 ? 6 : 18;
    final remaining = seconds - clock.elapsed.inSeconds;
    if (remaining <= 0) break;
    final gap = Duration(seconds: cadence) - timer.elapsed;
    if (gap.isNegative) continue;
    await Future<void>.delayed(
      gap.inSeconds > remaining ? Duration(seconds: remaining) : gap,
    );
  } while (clock.elapsed.inSeconds < seconds);
  await round();
  if (seconds >= 3660) {
    check(samples.last['renewed'] == 3, 'not all sessions renewed');
  }
  final last = (await a.read(ab)).messages.last;
  check(
    await control({'action': 'revoke', 'device': atB.deviceId}) == true,
    'device not found during revocation',
  );
  await until<bool>('revoked device left directory', () async {
    final directory = await roster(a);
    return directory.ready && directory.devices.isEmpty ? true : null;
  });
  var rejected = false;
  try {
    await a.send(ab, '松果撤销后禁止投递', id: a.newId());
  } on ChatFailure {
    rejected = true;
  }
  check(
    rejected && (await a.read(ab)).messages.last == last,
    'revocation failed or changed prior history',
  );
  await until<bool>(
    'revoked Host rejected by account service',
    () async =>
        await control({'action': 'revocation_observed'}) == true ? true : null,
  );
  check(
    await control({'action': 'inferences', 'host': 'B'}) == rounds,
    'revoked host ran the rejected turn',
  );
  turnTimes.sort();
  Map<String, int> range(String host, String key) {
    final data = samples.map((s) => s[host][key] as int).toList();
    final start = data.first, end = data.last;
    data.sort();
    return {
      'start': start,
      'median': data[data.length ~/ 2],
      'peak': data.last,
      'end': end,
      'growth': end - start,
    };
  }

  log(
    'RESULT ${jsonEncode({
      'seconds': clock.elapsed.inSeconds,
      'turns': rounds * 2,
      'samples': samples.length,
      'p50_ms': turnTimes[turnTimes.length ~/ 2],
      'p95_ms': turnTimes[(turnTimes.length * 0.95).ceil() - 1],
      'restarts': interruptions,
      'renewed': samples.last['renewed'],
      for (final host in hosts) host: {for (final counter in counters) counter: range(host, counter)},
    })}',
  );
  log(
    'PASS  simultaneous private chat, offline directory, exact receipts, restart, isolation, drained queues and revocation',
  );
}
