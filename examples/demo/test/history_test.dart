import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_demo/onagents_demo.dart';
import 'package:onagents_demo_app/session.dart';
import 'package:onagents_demo_app/timeline.dart';

void main() {
  test('stream ignores duplicates and keeps authors separate', () {
    final live = StreamPosts();
    addTearDown(live.dispose);
    for (final id in ['a', 'b']) {
      for (final i in [0, 0, 1, 1]) {
        live.add(
          TextDelta(
            roomId: 'weekly',
            author: id,
            postId: id,
            index: i,
            fragment: '$id$i',
          ),
        );
      }
    }
    expect(live.posts.map((p) => p.text), ['a0a1', 'b0b1']);
    live.reconcile(null);
    expect(live.posts, isEmpty);
  });

  test('partial text notifications stay with the originating author', () {
    final stream = StreamPosts();
    addTearDown(stream.dispose);
    var structure = 0, editor = 0, reader = 0;
    stream.structure.addListener(() => structure++);
    void emit(String id, String author, int i) => stream.add(
      TextDelta(
        roomId: 'weekly',
        postId: id,
        author: author,
        index: i,
        fragment: '$author-$i',
      ),
    );
    emit('a', 'editor', 0);
    emit('b', 'reader', 0);
    stream.textFor('a').addListener(() => editor++);
    stream.textFor('b').addListener(() => reader++);
    emit('a', 'reader', 1);
    emit('a', 'editor', 1);
    emit('a', 'editor', 1);
    expect([structure, editor, reader], [2, 1, 0]);
    expect(stream.posts.first.text, 'editor-0editor-1');
    stream.reconcile(null);
    expect(structure, 3);
    expect(stream.posts, isEmpty);
  });

  testWidgets(
    '10k messages open at the tail and streaming leaves an older reading position intact',
    (t) async {
      final session = Session(endpoint: '');
      addTearDown(session.dispose);
      await t.pump();
      final room = session.workspace!.rooms.first;
      room.current!.phase = Phase.RUNNING;
      room.posts
        ..clear()
        ..addAll(
          List.generate(
            10000,
            (i) => Post(id: 'h$i', text: '历史 $i', author: 'reader'),
          ),
        );
      final live = session.live(room.spec.id);
      void emit(int index) {
        for (final id in ['reader', 'editor', 'reviewer', 'ideas']) {
          live.add(
            TextDelta(
              roomId: room.spec.id,
              postId: id,
              author: id,
              index: index,
              fragment: '片段 $index',
            ),
          );
        }
      }

      emit(0);
      await t.pumpWidget(
        MaterialApp(home: Scaffold(body: Timeline(room, session))),
      );
      await t.pump();
      await t.pump();
      expect(find.text('历史 0'), findsNothing);
      expect(find.text('历史 9999'), findsOneWidget);
      expect(find.text('片段 0 ▍'), findsNWidgets(4));
      expect(find.byType(Message).evaluate().length, lessThan(40));
      final list = find.byType(CustomScrollView);
      await t.drag(list, const Offset(0, 420));
      await t.pumpAndSettle();
      final scroll = t.state<ScrollableState>(find.byType(Scrollable)).position;
      final before = scroll.pixels;
      expect(scroll.extentAfter, greaterThan(100));
      emit(1);
      await t.pumpAndSettle();
      expect(scroll.pixels, closeTo(before, 0.1));
    },
  );
}
