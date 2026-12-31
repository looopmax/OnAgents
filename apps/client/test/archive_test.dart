import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/settings/archive.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'local_test.dart' show MemoryLink, fixture;

class _ArchiveLink extends MemoryLink {
  _ArchiveLink({this.canRetire = true, this.reject = false})
    : super(fixture(null));
  final bool canRetire;
  final bool reject;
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
    if (reject && op.action == ArchiveAction.ARCHIVE_ROTATE) {
      return Reply(version: protocolVersion, error: '换码请求被拒绝。');
    }
    final result = ArchiveResult(
      archiveId: 'a' * 32,
      restoredIds: ['a' * 32],
      total: 2,
      originDevice: 'old-device',
      canRetireOrigin: canRetire,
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

Future<void> _showArchives(WidgetTester t, _ArchiveLink link) async {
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
}

Future<void> _unlock(WidgetTester t, String code) async {
  await t.tap(find.text('已恢复的只读档案'));
  await t.pumpAndSettle();
  await t.enterText(find.byType(TextField), code);
  await t.pump();
  await t.tap(find.text('确认'));
  await t.pumpAndSettle();
}

void main() {
  for (final (available, selected, reject) in [
    (true, true, false),
    (true, false, false),
    (false, false, false),
    (true, true, true),
  ]) {
    testWidgets('换码可撤销=$available 勾选=$selected 服务拒绝=$reject', (t) async {
      final link = _ArchiveLink(canRetire: available, reject: reject);
      await _showArchives(t, link);
      await _unlock(t, '1' * 64);
      await t.tap(find.text('更换恢复码'));
      await t.pumpAndSettle();
      final retire = find.text('原设备已遗失，同时撤销原登录和设备注册');
      expect(retire, available ? findsOneWidget : findsNothing);
      if (available) {
        expect(find.textContaining('old-device'), findsOneWidget);
        expect(find.textContaining('补撤原设备'), findsOneWidget);
      } else {
        expect(find.textContaining('当前无法撤销'), findsOneWidget);
      }
      if (selected) {
        await t.tap(retire);
        await t.pumpAndSettle();
        expect(find.textContaining('补撤原设备'), findsNothing);
      }
      await t.tap(find.text('已单独保存新的恢复码'));
      await t.pumpAndSettle();
      await t.tap(find.text('确认'));
      await t.pumpAndSettle();
      final op = link.calls
          .where((c) => c.action == ArchiveAction.ARCHIVE_ROTATE)
          .single;
      expect(op.retireOrigin, selected);
      expect(op.archiveId, 'a' * 32);
      expect(op.recoveryCode, '1' * 64);
      expect(op.newCode, hasLength(64));
      if (reject) {
        expect(find.text('换码请求被拒绝。'), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
      } else {
        expect(
          find.textContaining(selected ? '已撤销原登录' : '未执行撤销'),
          findsOneWidget,
        );
      }
    });
  }

  testWidgets('只读备份核验、取消换码、后台上锁与拒绝后无明文', (t) async {
    final link = _ArchiveLink();
    await _showArchives(t, link);
    await _unlock(t, '0' * 64);
    expect(find.text('恢复码不正确。'), findsOneWidget);
    expect(find.textContaining('合成的两版记录'), findsNothing);
    await _unlock(t, '1' * 64);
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
