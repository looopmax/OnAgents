import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/design.dart';
import 'package:onagents/local/compare.dart';
import 'package:onagents/local/generated/local.pb.dart';
import 'package:onagents/local/page.dart';
import 'package:onagents/local/prompts.dart';
import 'package:onagents/local/session.dart';
import 'package:onagents/local/transport.dart';

class MemoryLink implements LocalTransport {
  MemoryLink(this.snapshot, {this.running = true});
  Snapshot snapshot;
  bool running;
  bool legacy = false;
  bool jobStartedDuringUpgrade = false;
  int starts = 0;
  final requests = <Command>[];
  bool dropNext = false;
  Completer<Reply>? pending;
  @override
  Future<void> start() async {
    starts++;
    running = true;
  }

  @override
  Future<Reply> request(Command c) async {
    requests.add(c);
    if (!running) throw const HarnessUnavailable();
    if (legacy) {
      if (c.version == 2 && c.operation == Operation.SYNC) {
        throw const LegacyHarness();
      }
      if (c.version != 1) throw const FormatException();
      if (c.operation == Operation.SYNC) {
        return Reply(version: 1, snapshot: snapshot.deepCopy());
      }
      if (c.operation == Operation.STOP_HOST && c.expectedActivity.isEmpty) {
        if (jobStartedDuringUpgrade) return Reply(version: 1, error: 'busy');
        legacy = running = false;
        return Reply(version: 1, stopping: true);
      }
      throw StateError('unexpected v1 operation');
    }
    if (dropNext) {
      dropNext = false;
      throw StateError('disconnected');
    }
    if (c.operation == Operation.SYNC && pending != null) {
      return pending!.future;
    }
    if (c.operation == Operation.SAVE_MEMBER) snapshot.member = c.member;
    if (c.operation == Operation.SAVE_TEAM) {
      final group = c.team.deepCopy();
      if (group.id == 0) group.id = snapshot.teams.length + 1;
      group.revision++;
      snapshot.teams.removeWhere((team) => team.id == group.id);
      snapshot.teams.add(group);
    }
    if (c.operation == Operation.STOP_HOST) {
      running = false;
      return Reply(version: 2, stopping: true);
    }
    if (c.operation == Operation.START) {
      snapshot.selected = fixture(Stage.REVIEW).selected..row.goal = c.text;
    }
    if (c.operation == Operation.APPROVE) snapshot = fixture(Stage.REVIEW);
    if (c.operation == Operation.DECLINE) snapshot = fixture(Stage.DECLINED);
    if (c.operation == Operation.REVISE) {
      snapshot = fixture(Stage.WAITING, versions: 1)
        ..selected.instruction = c.text;
    }
    if (c.operation == Operation.ACCEPT) {
      snapshot = fixture(Stage.ACCEPTED, versions: c.draftVersion);
    }
    return Reply(version: 2, snapshot: snapshot.deepCopy());
  }
}

Snapshot fixture(Stage? stage, {int? versions}) {
  final member = Member(name: '小棠', instructions: '根据资料核对发布计划。', avatar: 1);
  final row = TaskRow(
    id: 7,
    revision: 4,
    goal: '整理本周进展',
    stage: stage,
    memberName: '小棠',
  );
  return Snapshot(
    member: member,
    model: Model(
      engine: true,
      stage: InstallStage.READY,
      name: '本机模型',
      size: 400,
    ),
    total: stage == null ? 0 : 1,
    history: stage == null ? [] : [row],
    busyTask: stage == Stage.RUNNING ? 7 : 0,
    activityId: stage == Stage.RUNNING ? 'generation-A' : '',
    selected: stage == null
        ? null
        : Task(
            row: row,
            member: member,
            sources: [Source(path: '/文档/周记.md', bytes: 62)],
            drafts: List.generate(
              versions ?? (stage == Stage.REVIEW ? 1 : 0),
              (index) => Draft(version: index + 1, text: '第${index + 1}版报告'),
            ),
          ),
  );
}

Future<void> show(
  WidgetTester t,
  MemoryLink link, {
  Size size = const Size(1320, 860),
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: LocalPage(transport: link),
    ),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 350));
}

Future<void> tap(WidgetTester t, Finder finder) async {
  await t.ensureVisible(finder.first);
  await t.tap(finder.first);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'switching an idle old Harness requires confirmation and only starts once',
    (t) async {
      final link = MemoryLink(fixture(Stage.ACCEPTED, versions: 1))
        ..legacy = true;
      await show(t, link);
      expect(link.requests.single.operation, Operation.SYNC);
      expect(link.starts, 0);
      await tap(t, find.text('升级服务'));
      expect(find.text('升级本机服务？'), findsOneWidget);
      await tap(t, find.byTooltip('关闭'));
      expect(link.requests, hasLength(1));
      await tap(t, find.text('升级服务'));
      await tap(t, find.text('确认升级'));
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('第1版报告'), findsOneWidget);
      expect(link.starts, 1);
      final stop = link.requests
          .where((c) => c.operation == Operation.STOP_HOST)
          .single;
      expect(stop.version, 1);
      expect(stop.commandId, isNotEmpty);
      expect(stop.expectedActivity, isEmpty);
      expect(link.requests.last.version, 2);
      await t.pumpWidget(const SizedBox());
    },
  );

  test(
    'a busy legacy job or a job that races confirmation cannot be stopped',
    () async {
      final link = MemoryLink(fixture(Stage.RUNNING))..legacy = true;
      final session = LocalSession(link);
      addTearDown(session.dispose);
      await session.connect();
      expect(session.legacy, isTrue);
      await session.connect(upgrade: true);
      expect(link.requests.every((c) => c.operation == Operation.SYNC), isTrue);
      expect(session.error, contains('仍在工作'));
      link.snapshot = fixture(null)..model.stage = InstallStage.DOWNLOADING;
      await session.connect(upgrade: true);
      expect(link.requests.every((c) => c.operation == Operation.SYNC), isTrue);
      link.snapshot = fixture(null);
      link.jobStartedDuringUpgrade = true;
      await session.connect(upgrade: true);
      expect(
        link.requests.where((c) => c.operation == Operation.STOP_HOST),
        hasLength(1),
      );
      expect(link.running, isTrue);
      expect(session.online, isFalse);
      expect(session.error, contains('状态有变化'));
      expect(link.starts, 0);
    },
  );

  testWidgets('out of budget keeps acceptance available but disables edits', (
    t,
  ) async {
    final view = fixture(Stage.REVIEW)..selected.budgetExhausted = true;
    final link = MemoryLink(view);
    await show(t, link);
    expect(find.textContaining('不足以改稿'), findsOneWidget);
    expect(
      t
          .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '要求修改'))
          .onPressed,
      isNull,
    );
    await tap(t, find.text('验收 v1'));
    expect(find.text('已验收的成果'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  test(
    'moving or indenting a line is not a deletion, duplicates still count',
    () {
      expect(changedLines(['A', 'B', '', 'A', 'C'], ['  B ', 'A']), [
        false,
        false,
        false,
        true,
        true,
      ]);
    },
  );

  for (final size in [const Size(1320, 860), const Size(350, 660)]) {
    testWidgets('compare saved versions without new work at $size', (t) async {
      final view = fixture(Stage.REVIEW, versions: 2);
      final drafts = view.selected.drafts;
      drafts.first.text = '周四计划发布\n冷启动从 3 秒降到 2 秒\n周五完成发布';
      drafts.last.text = '周五完成发布\n周四计划发布';
      drafts.last.instruction = '先说实际进度，再说计划';
      final link = MemoryLink(view);
      await show(t, link, size: size);
      await tap(t, find.text('对比上一版'));
      expect(find.text('版本对比'), findsOneWidget);
      expect(find.text('移除或改写 1 行'), findsOneWidget);
      expect(find.text('新增或改写 0 行'), findsOneWidget);
      expect(t.takeException(), isNull);
      await tap(t, find.byTooltip('关闭'));
      expect(
        link.requests.every((cmd) => cmd.operation == Operation.SYNC),
        isTrue,
      );
      expect(find.text('验收 v2'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  }

  test('a lost approval receipt never triggers an automatic replay', () async {
    final link = MemoryLink(fixture(Stage.WAITING));
    final session = LocalSession(link);
    addTearDown(session.dispose);
    await session.connect();
    final target = session.task!;
    link.dropNext = true;
    expect(await session.submit(Operation.APPROVE, target: target), isFalse);
    expect(session.online, isFalse);
    expect(await session.submit(Operation.APPROVE, target: target), isFalse);
    link.snapshot = fixture(Stage.REVIEW);
    await session.connect();
    expect(session.task!.row.stage, Stage.REVIEW);
    expect(
      link.requests.where((c) => c.operation == Operation.APPROVE),
      hasLength(1),
    );
    expect(link.starts, 0);
  });

  test('an older in-flight sync cannot replace a committed decision', () async {
    final link = MemoryLink(fixture(Stage.WAITING));
    final session = LocalSession(link);
    addTearDown(session.dispose);
    await session.connect();
    final old = Reply(version: 2, snapshot: link.snapshot.deepCopy());
    link.pending = Completer<Reply>();
    final pending = session.refresh();
    expect(
      await session.submit(Operation.DECLINE, target: session.task),
      isTrue,
    );
    link.pending!.complete(old);
    await pending;
    expect(session.task!.row.stage, Stage.DECLINED);
    expect(link.requests.last.revision, 4);
  });

  test('only a missing listener permits one launch', () async {
    final link = MemoryLink(fixture(null))..dropNext = true;
    final session = LocalSession(link);
    addTearDown(session.dispose);
    await session.connect();
    expect(link.starts, 0);
    expect(session.error, isNotEmpty);
    link.running = false;
    await Future.wait([
      session.connect(),
      session.connect(),
      session.connect(),
    ]);
    expect(link.starts, 1);
    expect(session.online, isTrue);
    expect(link.requests.every((c) => c.operation == Operation.SYNC), isTrue);
  });

  testWidgets(
    'cold launch starts the harness and leaves model installation to the user',
    (t) async {
      final link = MemoryLink(
        Snapshot(model: Model(name: 'Qwen3', engine: true)),
        running: false,
      );
      await show(t, link);
      expect(link.starts, 1);
      expect(find.text('发起任务'), findsNothing);
      expect(find.text('启用服务'), findsNothing);
      expect(link.requests.every((c) => c.operation == Operation.SYNC), isTrue);
      await tap(t, find.text('设置成员'));
      await t.enterText(find.byType(TextFormField).first, '星禾');
      await tap(t, find.widgetWithText(FilledButton, '创建成员'));
      expect(link.snapshot.member.name, '星禾');
      expect(find.text('选择模型'), findsOneWidget);
      await tap(t, find.text('选择模型'));
      expect(find.text('导入 GGUF'), findsOneWidget);
      expect(find.text('下载模型'), findsOneWidget);
      expect(link.requests.any((c) => c.operation == Operation.START), isFalse);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'approval binds the displayed revision and revision requests show the source again',
    (t) async {
      final link = MemoryLink(fixture(Stage.WAITING));
      await show(t, link);
      expect(find.text('/文档/周记.md'), findsOneWidget);
      await tap(t, find.text('允许本次'));
      final grant = link.requests.last;
      expect(grant.operation, Operation.APPROVE);
      expect(grant.taskId, 7);
      expect(grant.revision, 4);
      expect(grant.paths, isEmpty);
      await tap(t, find.text('要求修改'));
      await t.enterText(find.byType(TextField), '按风险排序');
      await t.pump();
      await tap(t, find.text('提交修改意见'));
      final edit = link.requests.singleWhere(
        (c) => c.operation == Operation.REVISE,
      );
      expect(edit.draftVersion, 1);
      expect(edit.text, '按风险排序');
      expect(find.text('允许本次'), findsOneWidget);
      expect(find.text('验收 v1'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'only latest version can be accepted and a previous version can be viewed',
    (t) async {
      final link = MemoryLink(fixture(Stage.REVIEW, versions: 2));
      await show(t, link);
      await tap(t, find.byTooltip('查看其他版本'));
      await tap(t, find.textContaining('v1   '));
      expect(find.text('第1版报告'), findsOneWidget);
      expect(find.text('验收 v1'), findsNothing);
      expect(find.text('要求修改'), findsNothing);
      await tap(t, find.text('返回最新版本'));
      await tap(t, find.text('验收 v2'));
      expect(link.requests.last.draftVersion, 2);
      expect(find.text('已验收的成果'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a route change preserves the explicit stop for this client', (
    t,
  ) async {
    final link = MemoryLink(fixture(null));
    final session = LocalSession(link);
    addTearDown(session.dispose);
    await session.connect();
    Future<void> open() => t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: LocalPage(session: session),
      ),
    );
    await open();
    expect(
      await session.submit(Operation.STOP_HOST, expectedActivity: ''),
      isTrue,
    );
    await t.pumpWidget(const SizedBox());
    final requests = link.requests.length;
    await open();
    await t.pump(const Duration(seconds: 12));
    expect(link.starts, 0);
    expect(link.requests, hasLength(requests));
    expect(find.text('重新启动'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('stopping a running service requires a distinct confirmation', (
    t,
  ) async {
    final link = MemoryLink(fixture(Stage.RUNNING));
    await show(t, link);
    await t.tap(find.byTooltip('停止本机服务'));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('正在生成的任务会中断'), findsOneWidget);
    expect(find.textContaining('「整理本周进展」'), findsOneWidget);
    expect(link.running, isTrue);
    link.snapshot.activityId = 'generation-B';
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
    await t.tap(find.text('停止服务'));
    await t.pumpAndSettle();
    expect(link.running, isFalse);
    expect(link.requests.last.operation, Operation.STOP_HOST);
    expect(link.requests.last.expectedActivity, 'generation-A');
    await t.pump(const Duration(seconds: 10));
    expect(link.running, isFalse);
    expect(link.starts, 0);
    await t.tap(find.text('重新启动'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 350));
    expect(link.starts, 1);
    expect(link.running, isTrue);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('team and individual composers keep distinct unsent goals', (
    t,
  ) async {
    final link = MemoryLink(fixture(null));
    await show(t, link);
    await t.enterText(find.byType(TextField), '留给个人的未发草稿');
    await tap(t, find.text('创建第一个小组'));
    await tap(t, find.text('保存配置'));
    expect(link.requests.last.operation, Operation.SAVE_TEAM);
    expect(find.textContaining('想让周报组'), findsOneWidget);
    expect(find.text('留给个人的未发草稿'), findsNothing);
    await t.enterText(find.byType(TextField), '小组工作');
    await t.pump();
    await tap(t, find.text('发起任务'));
    expect(link.requests.any((c) => c.operation == Operation.START), isFalse);
    await tap(t, find.text('新任务'));
    expect(find.text('留给个人的未发草稿'), findsOneWidget);
    await tap(t, find.byKey(const ValueKey('team-1')));
    expect(find.text('小组工作'), findsOneWidget);
    expect(
      link.requests.where((c) => c.operation == Operation.SAVE_TEAM),
      hasLength(1),
    );
    await t.pumpWidget(const SizedBox());
  });

  test(
    'starting a team task sends a frozen reference without role text',
    () async {
      final link = MemoryLink(fixture(null));
      final session = LocalSession(link);
      addTearDown(session.dispose);
      await session.connect();
      final team = newLocalTeam(link.snapshot.member)
        ..id = 2
        ..revision = 7;
      expect(
        await session.submit(
          Operation.START,
          team: team,
          text: '选择一份资料',
          paths: ['/demo.txt'],
        ),
        isTrue,
      );
      expect(link.requests.last.team, Team(id: 2, revision: 7));
      expect(link.requests.last.hasMember(), isFalse);
    },
  );

  for (final size in [const Size(350, 660), const Size(1320, 860)]) {
    testWidgets('team approval and reopening the same task at $size', (
      t,
    ) async {
      final view = fixture(Stage.WAITING);
      final group = newLocalTeam(view.member)
        ..id = 1
        ..revision = 1;
      view.teams.add(group);
      view.pendingByTeam[1] = view.selected.row.id;
      view.selected.team = group;
      view.selected.row.teamId = 1;
      final link = MemoryLink(view);
      await show(t, link, size: size);
      expect(find.textContaining('允许资料员知秋'), findsOneWidget);
      expect(find.textContaining('最多共享 8 段'), findsOneWidget);
      if (size.width < 790) await tap(t, find.byTooltip('打开导航'));
      await tap(t, find.text('继续任务'));
      expect(link.requests.last.operation, Operation.SYNC);
      expect(link.requests.last.taskId, 7);
      await tap(t, find.text('拒绝'));
      expect(link.requests.last.operation, Operation.DECLINE);
      expect(link.requests.last.revision, 4);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  }

  for (final size in [
    const Size(390, 700),
    const Size(760, 360),
    const Size(1130, 740),
  ]) {
    testWidgets('new task and approval fit a $size window', (t) async {
      final link = MemoryLink(fixture(null));
      await show(t, link, size: size);
      await tap(t, find.text('整理周报'));
      await tap(t, find.text('发起任务'));
      expect(link.requests.last.operation, Operation.START);
      expect(link.requests.last.text, contains('项目代号'));
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      final review = MemoryLink(fixture(Stage.WAITING));
      await show(t, review, size: size);
      await tap(t, find.text('拒绝'));
      expect(find.text('重新申请读取'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  }
}
