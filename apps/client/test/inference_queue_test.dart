import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/local/inference_queue.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'local_test.dart' show MemoryLink, fixture;

void main() {
  testWidgets('排队任务允许显式改为未知价格；确认取消时绑定原队列版本', (t) async {
    final row = InferenceQueueRow(
      id: 'queued-1',
      label: '待执行的摘要',
      revision: 3,
      paused: true,
      reason: '接口价格未知，预算暂停',
      limits: InferenceRunLimits(calls: 4, seconds: 60, externalUsdCents: 0),
    );
    final link = MemoryLink(
      fixture(null)
        ..taskRecipient = TaskRecipient(binding: 'model-A')
        ..inferenceQueue = LocalInferenceQueue(rows: [row]),
    );
    final session = LocalSession(link);
    await session.connect();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ListView(children: [InferenceQueueList(session)])),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('待执行的摘要'), findsOneWidget);
    await t.tap(find.byTooltip('调整预算'));
    await t.pumpAndSettle();
    expect(find.textContaining('需要明确改为'), findsOneWidget);
    await t.tap(find.text('限制金额'));
    await t.pumpAndSettle();
    await t.tap(find.text('允许未知价格').last);
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('确认这份预算'));
    await t.tap(find.text('确认这份预算'));
    await t.pumpAndSettle();
    final changed = link.requests
        .lastWhere((c) => c.operation == Operation.INFERENCE_QUEUE)
        .queueControl;
    expect(changed.confirm, isTrue);
    expect(changed.limits.hasExternalUsdCents(), isFalse);
    expect(changed.recipient, 'model-A');
    expect(changed.id, 'queued-1');
    await t.tap(find.byTooltip('取消排队'));
    await t.pumpAndSettle();
    await t.tap(find.text('取消排队').last);
    await t.pumpAndSettle();
    final cancel = link.requests
        .lastWhere((c) => c.operation == Operation.INFERENCE_QUEUE)
        .queueControl;
    expect(cancel.cancel, isTrue);
    expect(cancel.revision, 3);
    session.dispose();
  });
}
