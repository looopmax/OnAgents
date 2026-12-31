import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/settings/archive.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'local_test.dart' show MemoryLink, fixture;

class _ArchiveLink extends MemoryLink {
  _ArchiveLink() : super(fixture(null));
  final calls = <ArchiveControl>[];
  @override
  Future<Reply> request(Command command) async {
    expect(command.operation, Operation.ACCOUNT_BACKUP);
    expect(command.archive.owner, 'same-account');
    final op = command.archive;
    calls.add(op.deepCopy());
    if (op.action == ArchiveAction.ARCHIVE_READ &&
        op.recoveryCode == '0' * 64) {
      return Reply(version: protocolVersion, error: '恢复码不正确。');
    }
    final result = ArchiveResult(
      archiveId: 'a' * 32,
      restoredIds: ['a' * 32],
      total: 2,
      originDevice: 'old-device',
      canRetireOrigin: true,
      entries: [
        ArchiveEntry(kind: 'member', thread: 'group/test', title: '校对'),
        ArchiveEntry(
          kind: 'message',
          thread: 'group/test',
          body: '合成的两版记录',
          goalId: 'review',
          version: 2,
        ),
      ],
    );
    return Reply(version: protocolVersion, archive: result);
  }
}

void main() {
  testWidgets('只读备份核验、取消换码、后台上锁与拒绝后无明文', (t) async {
    final link = _ArchiveLink();
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () =>
                openArchives(c, ConversationClient(link, 'same-account')),
            child: const Text('设置'),
          ),
        ),
      ),
    );
    await t.tap(find.text('设置'));
    await t.pumpAndSettle();
    Future<void> unlock(String code) async {
      await t.tap(find.text('已恢复的只读档案'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), code);
      await t.pump();
      await t.tap(find.text('确认'));
      await t.pumpAndSettle();
    }

    await unlock('0' * 64);
    expect(find.text('恢复码不正确。'), findsOneWidget);
    expect(find.textContaining('合成的两版记录'), findsNothing);
    await unlock('1' * 64);
    expect(find.text('成员 · 校对'), findsOneWidget);
    expect(find.textContaining('第 2 版'), findsOneWidget);
    await t.tap(find.text('更换恢复码'));
    await t.pumpAndSettle();
    expect(
      t.widget<FilledButton>(find.widgetWithText(FilledButton, '确认')).onPressed,
      isNull,
    );
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    expect(
      link.calls.where((c) => c.action == ArchiveAction.ARCHIVE_ROTATE),
      isEmpty,
    );
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await t.pumpAndSettle();
    expect(find.textContaining('合成的两版记录'), findsNothing);
    expect(find.text('已恢复的只读档案'), findsOneWidget);
  });
}
