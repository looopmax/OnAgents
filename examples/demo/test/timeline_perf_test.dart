import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_demo/onagents_demo.dart';
import 'package:onagents_demo_app/session.dart';
import 'package:onagents_demo_app/timeline.dart';

void main() {
  testWidgets('Timeline keeps each live text in one local repaint boundary', (
    tester,
  ) async {
    final session = Session(endpoint: '');
    addTearDown(session.dispose);
    await tester.pump();

    final workspace = session.workspace!;
    final room = workspace.rooms.first;
    room.current!.phase = Phase.RUNNING;
    room.posts
      ..clear()
      ..addAll(
        List.generate(
          10000,
          (i) => Post(id: 'history-$i', author: 'reader', text: 'history $i'),
        ),
      );
    final live = session.live(room.spec.id);
    for (final agent in workspace.agents.take(4)) {
      live.add(
        TextDelta(
          roomId: room.spec.id,
          postId: 'live-${agent.id}',
          author: agent.id,
          index: 0,
          fragment: 'stream-${agent.id}',
        ),
      );
    }

    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: Timeline(room, session))),
    );
    await tester.pump();

    expect(find.byType(Message).evaluate().length, lessThan(40));
    for (final agent in workspace.agents.take(4)) {
      final text = find.text('stream-${agent.id} ▍');
      expect(text, findsOneWidget);
      var localBoundaries = 0;
      tester.element(text).visitAncestorElements((ancestor) {
        if (ancestor.widget is ListenableBuilder) return false;
        if (ancestor.widget is RepaintBoundary) localBoundaries++;
        return true;
      });
      expect(localBoundaries, 1, reason: 'stream for ${agent.id}');
    }
  });
}
