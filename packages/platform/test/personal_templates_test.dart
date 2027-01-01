import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_platform/onagents_platform.dart';

void main() {
  late Directory root;
  setUp(
    () async => root = await Directory.systemTemp.createTemp('oa-templates-'),
  );
  tearDown(() async => root.delete(recursive: true));
  const first = (name: '每周汇报', objective: '梳理进展，列出风险', consult: true);
  const second = (name: '回顾', objective: '回顾结果', consult: false);
  test(
    'persist serially, do not overwrite duplicates, isolate accounts and remove',
    () async {
      final store = PersonalTemplateStore('owner-a', root: root);
      expect(await store.load(), isEmpty);
      expect(
        await Future.wait([
          store.add(first),
          store.add(second),
          store.add(first),
        ]),
        [true, true, false],
      );
      expect(await PersonalTemplateStore('owner-a', root: root).load(), [
        second,
        first,
      ]);
      expect(
        await PersonalTemplateStore('../owner-b', root: root).load(),
        isEmpty,
      );
      expect(await store.remove(second), isTrue);
      expect(await store.load(), [first]);
      expect(await store.remove(first), isTrue);
      expect(await store.load(), isEmpty);
    },
  );

  test(
    'malformed storage is preserved and rejected updates do not poison the queue',
    () async {
      final store = PersonalTemplateStore('owner', root: root);
      await expectLater(
        store.add((name: '', objective: 'Hi', consult: false)),
        throwsFormatException,
      );
      expect(await store.add(first), isTrue);
      final file = root.listSync(recursive: true).whereType<File>().single;
      await file.writeAsString('broken');
      await expectLater(store.add(second), throwsFormatException);
      expect(await file.readAsString(), 'broken');
    },
  );
}
