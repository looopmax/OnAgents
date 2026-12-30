// A long-running opt-in check. Do not advance the OS clock, edit either
// SQLite database or shorten the signed lifetime used by the shipping Host.
part of 'account_smoke.dart';

Future<void> exerciseOfflineDelivery(
  ConversationClient a,
  ConversationClient b,
  AccountAgent atA,
  AccountAgent atB,
  Future<dynamic> Function(Map<String, dynamic>) control,
) async {
  const kind = 'agent-chat-v1';
  final thread = 'remote/${atB.id}';
  Future<void> power(String name, String action) async {
    check(
      await control({'action': action, 'host': name}) == true,
      'Host state change was rejected',
    );
  }

  Future<int> envelopes() async =>
      await control({'action': 'count', 'kind': kind}) as int;
  Future<int> inferences() async =>
      await control({'action': 'inferences'}) as int;

  Future<void> accepted(int count) async {
    await until<bool>('mailbox receipt $count', () async {
      final actual = await envelopes();
      check(actual <= count, 'unexpected extra mailbox delivery');
      return actual == count ? true : null;
    });
  }

  Future<void> presence(
    ConversationClient client,
    AccountAgent peer,
    bool online,
  ) async {
    await until<bool>('peer heartbeat online=$online', () async {
      final directory = await roster(client);
      return directory.ready &&
              directory.devices.any(
                (d) =>
                    d.id == peer.deviceId &&
                    d.online == online &&
                    d.agents.any((agent) => agent.id == peer.id),
              )
          ? true
          : null;
    }, seconds: 85);
  }

  Future<ConversationView> settled(int history, ChatState state) async {
    final view = await until<ConversationView>('reply $history', () async {
      final snapshot = await a.read(thread);
      return snapshot.pending == 0 && snapshot.messages.length >= history
          ? snapshot
          : null;
    }, seconds: 65);
    check(
      view.messages.length == history && view.messages.last.state == state,
      'unexpected reply state or duplicate messages',
    );
    return view;
  }

  Future<void> blocked() async {
    try {
      await a.send(thread, '离线或撤销，不能发出。', id: a.newId());
    } on ChatFailure {
      return;
    }
    throw StateError('posted to an offline or revoked device');
  }

  // Power loss just before the sender notices the missing heartbeat.
  await power('B', 'offline');
  const first = '断网时已提交的松果。';
  await a.send(thread, first, id: a.newId());
  await accepted(1);
  await presence(a, atB, false);
  check(await inferences() == 0, 'receiver ran while powered off');
  log(
    'PASS  request stayed in the mailbox after the receiver heartbeat expired',
  );

  // A disappears before B reconnects. B must execute the request exactly once,
  // and the response must remain available through a second heartbeat expiry.
  await power('A', 'offline');
  await power('B', 'online');
  await accepted(2);
  await presence(b, atA, false);
  check(
    await inferences() == 1,
    'expected one invocation while sender offline',
  );
  await power('A', 'online');
  await presence(a, atB, true);
  final received = await settled(2, ChatState.POSTED);
  check(
    received.messages.first.text == first &&
        received.messages.last.text == 'B · 第 1 次回复',
    'acknowledged content lost',
  );
  log(
    'PASS  sender and receiver resumed in opposite order with the original transcript',
  );

  // A published an allowed request, but B stays off past the actual five
  // minute deadline. Neither a restart nor a later valid turn may revive it.
  await power('B', 'offline');
  const expired = '超过等待时间后不要执行的松果。';
  final elapsed = Stopwatch()..start();
  await a.send(thread, expired, id: a.newId());
  await accepted(3);
  await presence(a, atB, false);
  final timeout = await until<ConversationView>(
    'actual five minute deadline',
    () async {
      final view = await a.read(thread);
      if (view.pending == 0) return view;
      await Future<void>.delayed(const Duration(seconds: 2));
      return null;
    },
    seconds: 305,
  );
  check(
    elapsed.elapsed.inSeconds >= 298 &&
        timeout.messages.length == 4 &&
        timeout.messages.last.state == ChatState.REPLY_FAILED &&
        timeout.messages[1].text == received.messages.last.text,
    'incorrect offline deadline or history',
  );
  await blocked();
  check(
    await envelopes() == 3 && await inferences() == 1,
    'expired request ran or was sent again',
  );
  log(
    'PASS  original deadline elapsed after ${elapsed.elapsed.inSeconds}s, no resend and no new post to an offline Agent',
  );

  await power('B', 'online');
  await presence(a, atB, true);
  await a.send(thread, '重新上线后发送的松果。', id: a.newId());
  final resumed = await settled(6, ChatState.POSTED);
  final texts = (await control({'action': 'texts'}) as List).join(' ');
  check(
    resumed.messages.last.text == 'B · 第 2 次回复' &&
        resumed.messages[3].state == ChatState.REPLY_FAILED &&
        await inferences() == 2 &&
        await envelopes() == 5 &&
        !texts.contains(expired) &&
        texts.contains(first),
    'expired prompt restored, valid history omitted or duplicate inference',
  );
  log(
    'PASS  new turn after reconnect preserved valid context, expired prompt never executed',
  );

  await power('B', 'offline');
  await a.send(thread, '撤销前排队的松果。', id: a.newId());
  await accepted(6);
  check(
    await control({'action': 'revoke', 'device': atB.deviceId}) == true,
    'missing member',
  );
  await until<bool>('removal from A', () async {
    final directory = await roster(a);
    return directory.ready && directory.devices.isEmpty ? true : null;
  });
  await power('B', 'online');
  await until<bool>(
    'revoked device denied by account service',
    () async =>
        await control({'action': 'revocation_observed'}) == true ? true : null,
  );
  await blocked();
  check(
    await envelopes() == 6 &&
        await inferences() == 2 &&
        (await a.read(thread)).messages[1].text == received.messages.last.text,
    'revoked device ran a queued request or lost delivered history',
  );
  final audit = await control({'action': 'account_audit'}) as Map;
  check(
    (audit['violations'] as List).isEmpty,
    'possible plaintext on the account path',
  );
  log(
    'PASS  revocation during receiver outage blocked queued and new work, history retained',
  );
}
