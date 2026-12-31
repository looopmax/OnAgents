// dart --packages=.dart_tool/package_config.json stream_pressure.dart /abs/host [rounds] [hosts]
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show max;

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

import 'account_smoke.dart' show save;
import 'cluster_driver.dart';
import 'smoke_support.dart' show check, waitForFixtureProvider;

class Lane {
  Lane(this.index, this.socket, this.owner);
  final int index;
  final String socket, owner;
  ConversationClient connect() =>
      ConversationClient(NativeTransport('', socket), owner);
  late ConversationClient client = connect();
  static const thread = 'agent/writer';
  final first = <int>[], complete = <int>[];
  final history = <(int, String, String)>[];

  String prompt(int turn) => 'probe-$index-$turn!';
  String answer(int turn) =>
      List.generate(8, (part) => '$index:$turn:$part·').join();

  Future<ConversationView> observe(
    int turn,
    Stopwatch watch, {
    required bool partial,
  }) async {
    final expected = answer(turn);
    while (watch.elapsed < const Duration(seconds: 30)) {
      final view = await client.read(thread);
      final last = view.messages.last;
      if (last.state == ChatState.POSTED && view.pending == 0) {
        check(!partial && first.length == turn, 'stream never observed');
        check(
          last.text == expected && view.partial.isEmpty,
          'wrong final answer',
        );
        complete.add(watch.elapsedMilliseconds);
        return view;
      }
      check(
        last.state == ChatState.GENERATING,
        'unexpected state ${last.state}',
      );
      if (view.partial.isNotEmpty) {
        check(expected.startsWith(view.partial), 'unrelated partial');
        if (first.length < turn) first.add(watch.elapsedMilliseconds);
        if (partial) return view;
      }
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    throw TimeoutException('lane $index turn $turn');
  }

  Future<void> verify(int rounds, {required bool restarted}) async {
    final pages = <List<ChatMessage>>[];
    var before = 0;
    while (true) {
      final view = await client.read(thread, before: before);
      check(view.pending == 0 && view.partial.isEmpty, 'unfinished history');
      pages.add(view.messages);
      if (!view.hasMore) break;
      final next = view.messages.first.sequence;
      check(before == 0 || next < before, 'cursor stalled');
      before = next;
    }
    final rows = pages.reversed.expand((p) => p).toList();
    check(rows.length == rounds * 2, 'missing or extra rows: ${rows.length}');
    var previous = 0;
    for (final (i, row) in rows.indexed) {
      final turn = i ~/ 2 + 1;
      check(
        row.sequence > previous && row.state == ChatState.POSTED,
        'duplicate or non-final row',
      );
      previous = row.sequence;
      check(
        row.author == (i.isEven ? '' : 'writer') &&
            row.text == (i.isEven ? prompt(turn) : answer(turn)),
        'lane $index row $i mismatch',
      );
      final entry = (row.sequence, row.author, row.text);
      if (restarted) {
        check(history[i] == entry, 'restart changed row $i');
      } else {
        history.add(entry);
      }
    }
  }
}

Map<String, int> latency(List<int> data) {
  data.sort();
  return {
    'p50': data[((data.length * .50).ceil()) - 1],
    'p95': data[((data.length * .95).ceil()) - 1],
    'max': data.last,
  };
}

Future<void> main(List<String> args) async {
  final rounds = args.length > 1 ? int.parse(args[1]) : 64;
  final count = args.length > 2 ? int.parse(args[2]) : 3;
  check(
    rounds >= 4 && count >= 2 && count <= 6,
    'expected >=4 rounds and 2..6 Hosts',
  );
  final driver = ClusterDriver(
    await Process.start('python3', [
      '-B',
      'stream_cluster.py',
      File(args.first).absolute.path,
      '$rounds',
      '$count',
    ]),
  );
  await driver.run((info) async {
    final lanes = <Lane>[
      for (final (i, c) in (info['clients'] as List).indexed)
        Lane(i, c['socket'] as String, c['owner'] as String),
    ];
    Future<void> ready(Lane l) async {
      await waitForFixtureProvider(l.socket, info['url'] as String);
      l.client = l.connect();
    }

    await Future.wait(lanes.map(ready));
    await Future.wait(lanes.map((l) => save(l.client, '小棠')));
    final clock = Stopwatch()..start();
    final samples = <List<dynamic>>[];
    Future<void> sample(int turn, String phase) async {
      final result = await driver.request({'action': 'sample'});
      samples.add(result['points'] as List);
      stdout.writeln(
        jsonEncode({
          'round': turn,
          'phase': phase,
          'ms': clock.elapsedMilliseconds,
          'hosts': result['points'],
        }),
      );
    }

    await sample(0, 'baseline');
    for (var turn = 1; turn <= rounds; turn++) {
      final watch = Stopwatch()..start();
      await Future.wait(
        lanes.map(
          (l) =>
              l.client.send(Lane.thread, l.prompt(turn), id: l.client.newId()),
        ),
      );
      final streaming = await Future.wait(
        lanes.map((l) => l.observe(turn, watch, partial: true)),
      );
      await sample(turn, 'streaming');
      if (turn == rounds ~/ 2) {
        await Future.wait(
          lanes.map((l) async {
            final current = streaming[l.index];
            l.client = l.connect();
            final fresh = await l.observe(turn, watch, partial: true);
            check(
              fresh.messages.last.sequence == current.messages.last.sequence &&
                  fresh.partial.startsWith(current.partial),
              'lost active stream',
            );
          }),
        );
        await driver.request({'action': 'release'});
      }
      await Future.wait(
        lanes.map((l) => l.observe(turn, watch, partial: false)),
      );
      await sample(turn, 'settled');
    }
    await Future.wait(lanes.map((l) => l.verify(rounds, restarted: false)));
    final restart = Stopwatch()..start();
    await driver.request({'action': 'restart'});
    await Future.wait(lanes.map(ready));
    await Future.wait(lanes.map((l) => l.verify(rounds, restarted: true)));
    final elapsed = restart.elapsedMilliseconds;
    final end = await driver.request({'action': 'sample'});
    check(
      end['peak'] == count && (end['calls'] as List).every((n) => n == rounds),
      'not concurrent or repeated calls',
    );
    final trends = [
      for (var lane = 0; lane < count; lane++)
        {
          for (final key in [
            'rss_kib',
            'threads',
            'fds',
            'sockets',
            'waiting',
            'outbox',
            'incoming',
          ])
            key: {
              'start': samples.first[lane][key],
              'peak': samples.map((s) => s[lane][key] as int).reduce(max),
              'end': samples.last[lane][key],
            },
        },
    ];
    stdout.writeln(
      jsonEncode({
        'trends': trends,
        'status': 'PASS',
        'lanes': count,
        'rounds': rounds,
        'peakStreams': end['peak'],
        'calls': end['calls'],
        'firstPartialMs': latency(lanes.expand((l) => l.first).toList()),
        'postedMs': latency(lanes.expand((l) => l.complete).toList()),
        'restartAndVerifyMs': elapsed,
        'historyRows': rounds * count * 2,
        'errors': 0,
        'missing': 0,
        'duplicates': 0,
        'afterRestart': end['points'],
      }),
    );
  });
}
