// Run with flutter run --profile -t tool/stream_profile.dart on a native device.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show FrameTiming;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:onagents_demo/onagents_demo.dart';
import 'package:onagents_demo_app/session.dart';
import 'package:onagents_demo_app/timeline.dart';
import 'package:onagents_ui/onagents_ui.dart';

Future<void> main() async {
  if (!kProfileMode) {
    throw StateError('Use --profile to measure Flutter rendering.');
  }
  final binding = WidgetsFlutterBinding.ensureInitialized();
  final session = Session(endpoint: '');
  final ready = Completer<void>();
  session.addListener(() {
    if (session.online && !ready.isCompleted) ready.complete();
  });
  await ready.future;
  final ws = session.workspace!, room = ws.rooms.first;
  const history = 10000;
  room.current!.phase = Phase.RUNNING;
  room.posts
    ..clear()
    ..addAll(
      List.generate(
        history,
        (i) => Post(
          id: 'history-$i',
          author: ws.agents[i % 4].id,
          time: '09:41',
          text: '第 ${i + 1} 条记录 · 正在核对任务目标、时间和资料来源。',
        ),
      ),
    );
  final live = session.live(room.spec.id);
  final stats = <int>[], builds = <int>[], rasters = <int>[];
  var buildSlow = 0, rasterSlow = 0;
  void measure(List<FrameTiming> frames) {
    for (final frame in frames) {
      builds.add(frame.buildDuration.inMicroseconds);
      rasters.add(frame.rasterDuration.inMicroseconds);
      if (frame.buildDuration.inMicroseconds > 16667) buildSlow++;
      if (frame.rasterDuration.inMicroseconds > 16667) rasterSlow++;
      stats.add(
        math.max(
          frame.buildDuration.inMicroseconds,
          frame.rasterDuration.inMicroseconds,
        ),
      );
    }
  }

  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Timeline(room, session),
          ),
        ),
      ),
    ),
  );
  await binding.endOfFrame;
  await binding.endOfFrame;
  final before = ProcessInfo.currentRss;
  binding.addTimingsCallback(measure);
  final sw = Stopwatch()..start();
  const count = 1200;
  final fed = Completer<void>();
  var i = 0;
  Timer.periodic(const Duration(milliseconds: 50), (timer) {
    // Catch up after a slow frame while preserving each stream's order.
    final due = math.min(count, sw.elapsedMilliseconds ~/ 50);
    for (; i < due; i++) {
      for (var agent = 0; agent < 4; agent++) {
        final id = ws.agents[agent].id;
        live.add(
          TextDelta(
            roomId: room.spec.id,
            postId: 'live-$id',
            author: id,
            index: i,
            fragment: '$agent',
          ),
        );
      }
    }
    if (i == count) {
      timer.cancel();
      fed.complete();
    }
  });
  await fed.future;
  sw.stop();
  await binding.endOfFrame;
  // The engine delivers profile timings in batches.
  await Future<void>.delayed(const Duration(milliseconds: 1200));
  binding.removeTimingsCallback(measure);
  stats.sort();
  builds.sort();
  rasters.sort();
  int? p95(List<int> measurements) => measurements.isEmpty
      ? null
      : measurements[(measurements.length * .95).floor()];
  final ordered =
      live.posts.length == 4 &&
      live.posts.every((p) {
        final index = ws.agents.indexWhere((a) => a.id == p.author);
        return index >= 0 && p.text == '$index' * count;
      });
  final slow = stats.where((us) => us > 16667).length;
  final record = {
    'platform': Platform.operatingSystem,
    'history': room.posts.length,
    'streams': live.posts.length,
    'fragments': live.posts.fold(0, (sum, p) => sum + p.text.length),
    'contentValid': ordered,
    'elapsedMs': sw.elapsedMilliseconds,
    'frames': stats.length,
    'slowFrames': slow,
    'slowBuild': buildSlow,
    'slowRaster': rasterSlow,
    'slowFraction': stats.isEmpty ? null : slow / stats.length,
    'p95BuildUs': p95(builds),
    'p95RasterUs': p95(rasters),
    'p95MaxBuildRasterUs': p95(stats),
    'startRss': before,
    'endRss': ProcessInfo.currentRss,
    'maxRss': ProcessInfo.maxRss,
  };
  stdout.writeln('ONAGENTS_PROFILE ${jsonEncode(record)}');
  await stdout.flush();
  exit(
    !ordered || stats.length < count * .9
        ? 1
        : slow / stats.length >= .05
        ? 2
        : 0,
  );
}
