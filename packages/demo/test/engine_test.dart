import 'dart:async';

import 'package:onagents_demo/src/engine.dart';
import 'package:onagents_demo/src/generated/demo.pb.dart';
import 'package:onagents_demo/src/sample.dart';
import 'package:test/test.dart';

void main() {
  DemoEngine engine() {
    final value = DemoEngine(interval: const Duration(microseconds: 100));
    addTearDown(value.dispose);
    return value;
  }

  ClientCommand command(
    String id,
    Action action, {
    String room = 'weekly',
    String text = '',
    String task = '',
    int revision = 0,
    List<int> sources = const [],
    int artifactVersion = 0,
    Agent? agent,
    RoomSpec? roomSpec,
  }) => ClientCommand(
    protocolVersion: wireVersion,
    commandId: id,
    action: action,
    roomId: room,
    text: text,
    taskId: task,
    revision: revision,
    sources: sources,
    artifactVersion: artifactVersion,
    agent: agent,
    room: roomSpec,
  );

  Future<Task> waitForPhase(DemoEngine engine, Phase phase) async {
    final frame = await engine.frames
        .where((f) => f.hasSnapshot())
        .firstWhere((f) => f.snapshot.rooms.first.current?.phase == phase)
        .timeout(const Duration(seconds: 3));
    return frame.snapshot.rooms.first.current!;
  }

  void startAndApprove(DemoEngine e, List<int> ids) {
    final task = e.snapshot().snapshot.rooms.first.current!;
    expect(task.phase, Phase.REQUESTED);
    expect(
      e
          .dispatch(
            command(
              'approve',
              Action.APPROVE,
              task: task.id,
              revision: task.revision,
              sources: ids,
            ),
          )
          .error,
      isEmpty,
    );
  }

  group('review progression', () {
    test('approved full sources reach review and can be accepted', () async {
      final e = engine();
      startAndApprove(e, [1, 2, 3]);
      final review = await waitForPhase(e, Phase.REVIEW);
      expect(review.sources, [1, 2, 3]);
      expect(review.reports.single.summary, contains('周五正式上线'));
      expect(review.reports.single.risks, contains('回滚演练尚未完成'));
      final result = e.dispatch(
        command(
          'accept',
          Action.ACCEPT,
          task: review.id,
          revision: review.revision,
          artifactVersion: 1,
        ),
      );
      expect(result.error, isEmpty);
      expect(result.snapshot.rooms.first.current!.phase, Phase.ACCEPTED);
    });

    test('partial approval produces only supported claims', () async {
      final e = engine();
      startAndApprove(e, [2]);
      final review = await waitForPhase(e, Phase.REVIEW);
      expect(review.reports.single.summary, contains('未授权迭代计划'));
      expect(review.reports.single.risks, contains('未授权风险清单'));
      expect(review.sources, [2]);
    });

    test('refusal can finish without reading sources', () {
      final e = engine();
      final initial = e.snapshot().snapshot.rooms.first.current!;
      e.dispatch(
        command(
          'deny',
          Action.DENY,
          task: initial.id,
          revision: initial.revision,
        ),
      );
      final declined = e.snapshot().snapshot.rooms.first.current!;
      expect(declined.phase, Phase.DECLINED);
      e.dispatch(
        command(
          'offline',
          Action.WITHOUT_SOURCES,
          task: declined.id,
          revision: declined.revision,
        ),
      );
      final done = e.snapshot().snapshot.rooms.first.current!;
      expect(done.phase, Phase.REVIEW);
      expect(done.sources, isEmpty);
      expect(done.reports.single.summary, contains('尚未核实'));
    });

    test('running task can pause, resume, and cancel', () {
      final e = engine();
      final task = e.snapshot().snapshot.rooms.first.current!;
      e.dispatch(
        command(
          'approve',
          Action.APPROVE,
          task: task.id,
          revision: task.revision,
          sources: [1, 2, 3],
        ),
      );
      var current = e.snapshot().snapshot.rooms.first.current!;
      e.dispatch(
        command(
          'pause',
          Action.PAUSE,
          task: current.id,
          revision: current.revision,
        ),
      );
      current = e.snapshot().snapshot.rooms.first.current!;
      expect(current.phase, Phase.PAUSED);
      e.dispatch(
        command(
          'resume',
          Action.RESUME,
          task: current.id,
          revision: current.revision,
        ),
      );
      current = e.snapshot().snapshot.rooms.first.current!;
      expect(current.phase, Phase.RUNNING);
      e.dispatch(
        command(
          'cancel',
          Action.CANCEL,
          task: current.id,
          revision: current.revision,
        ),
      );
      expect(e.snapshot().snapshot.rooms.first.current!.phase, Phase.CANCELLED);
    });
  });

  group('source scope isolation', () {
    for (var mask = 1; mask < 8; mask++) {
      final approved = [
        for (var id = 1; id <= 3; id++)
          if (mask & (1 << (id - 1)) != 0) id,
      ];

      test('only displays authorized facts for sources $approved', () async {
        final e = engine();
        final frames = <ServerFrame>[];
        final reviewReady = Completer<void>();
        final sub = e.frames.listen((frame) {
          frames.add(frame);
          if (frame.hasSnapshot() &&
              frame.snapshot.rooms.first.current?.phase == Phase.REVIEW &&
              !reviewReady.isCompleted) {
            reviewReady.complete();
          }
        });

        final task = e.snapshot().snapshot.rooms.first.current!;
        final result = e.dispatch(
          command(
            'scope-$mask',
            Action.APPROVE,
            task: task.id,
            revision: task.revision,
            sources: approved,
          ),
        );
        expect(result.error, isEmpty);
        await reviewReady.future.timeout(const Duration(seconds: 3));
        await sub.cancel();

        final finished = e.snapshot().snapshot.rooms.first.current!;
        expect(finished.phase, Phase.REVIEW);
        expect(finished.sources, approved);
        final report = finished.reports.single;
        final reportText = '${report.summary} ${report.risks}';
        for (var id = 1; id <= 3; id++) {
          final allowed = approved.contains(id);
          expect(
            reportText.contains('[$id]'),
            allowed,
            reason: 'citation for source $id',
          );
        }

        // Snapshots carry persisted dialogue; delta frames carry the exact
        // transient text streamed before each post is committed.
        final visible = <String>[
          for (final frame in frames)
            if (frame.hasSnapshot())
              for (final post in frame.snapshot.rooms.first.posts) post.text,
          for (final frame in frames)
            if (frame.hasDelta()) frame.delta.fragment,
          report.summary,
          report.risks,
        ].join(' ');

        final withheldFacts = <int, List<String>>{
          1: ['周四'],
          2: ['周五', '首批用户', '迁移完成'],
          3: ['回滚演练', '下周一'],
        };
        for (final entry in withheldFacts.entries) {
          if (!approved.contains(entry.key)) {
            for (final fact in entry.value) {
              expect(
                visible,
                isNot(contains(fact)),
                reason: 'withheld source ${entry.key}: $fact',
              );
            }
          }
        }
      });
    }

    test('empty and out-of-range source selections are rejected', () {
      final e = engine();
      final task = e.snapshot().snapshot.rooms.first.current!;
      for (final (index, ids) in [
        (0, <int>[]),
        (1, <int>[0]),
        (2, <int>[4]),
        (3, <int>[1, 4]),
      ]) {
        final result = e.dispatch(
          command(
            'invalid-sources-$index',
            Action.APPROVE,
            task: task.id,
            revision: task.revision,
            sources: ids,
          ),
        );
        expect(result.error, contains('请选择有效'));
        expect(result.snapshot.rooms.first.current!.phase, Phase.REQUESTED);
        expect(result.snapshot.rooms.first.current!.sources, isEmpty);
      }
    });
  });

  test('duplicate command is idempotent and stale revisions are rejected', () {
    final e = engine();
    final task = e.snapshot().snapshot.rooms.first.current!;
    final approve = command(
      'same',
      Action.APPROVE,
      task: task.id,
      revision: task.revision,
      sources: [1],
    );
    final first = e.dispatch(approve);
    final duplicate = e.dispatch(approve);
    expect(duplicate.error, isEmpty);
    expect(duplicate.seq, first.seq);
    final stale = e.dispatch(
      command('stale', Action.PAUSE, task: task.id, revision: task.revision),
    );
    expect(stale.error, contains('状态已变化'));
    expect(stale.snapshot.rooms.first.current!.phase, Phase.RUNNING);
  });

  test('chat, agent creation, and group creation update the workspace', () {
    final e = engine();
    final beforePosts = e.snapshot().snapshot.rooms.first.posts.length;
    final chat = e.dispatch(command('chat', Action.CHAT, text: '请先同步一下进度'));
    expect(chat.error, isEmpty);
    expect(chat.snapshot.rooms.first.posts.length, beforePosts + 2);

    final savedAgent = e.dispatch(
      command(
        'agent',
        Action.SAVE_AGENT,
        agent: Agent(name: '小林', role: '分析师', style: 1),
      ),
    );
    expect(savedAgent.error, isEmpty);
    final agentId = savedAgent.focusId.substring(3);
    expect(savedAgent.snapshot.agents.any((a) => a.id == agentId), isTrue);
    expect(savedAgent.snapshot.findRoom('dm-$agentId'), isNotNull);

    final group = e.dispatch(
      command(
        'group',
        Action.SAVE_ROOM,
        roomSpec: RoomSpec(
          name: '分析小组',
          members: ['editor', agentId],
          lead: 'editor',
        ),
      ),
    );
    expect(group.error, isEmpty);
    expect(group.snapshot.findRoom(group.focusId)?.spec.members, [
      'editor',
      agentId,
    ]);
  });
}
