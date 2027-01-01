import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/local/page.dart';
import 'package:onagents_chat/onagents_chat.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'legacy_team_fixture.dart';

class MemoryLink implements LocalTransport {
  MemoryLink(this.snapshot, {this.running = true});
  Snapshot snapshot;
  bool running;
  bool legacy = false;
  int legacyVersion = 1;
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
      if (c.version == protocolVersion && c.operation == Operation.SYNC) {
        throw LegacyHarness(legacyVersion);
      }
      if (c.version != legacyVersion) throw const FormatException();
      if (c.operation == Operation.SYNC) {
        return Reply(version: legacyVersion, snapshot: snapshot.deepCopy());
      }
      if (c.operation == Operation.STOP_HOST && c.expectedActivity.isEmpty) {
        if (jobStartedDuringUpgrade) {
          return Reply(version: legacyVersion, error: 'busy');
        }
        legacy = running = false;
        return Reply(version: legacyVersion, stopping: true);
      }
      throw StateError('unexpected legacy operation');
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
      return Reply(version: protocolVersion, stopping: true);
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
    return Reply(version: protocolVersion, snapshot: snapshot.deepCopy());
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
    capabilities: HostCapabilities(
      deviceOnly: true,
      inference: true,
      modelManagement: true,
    ),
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
  testWidgets('local workspace keeps task history without extra sync entries', (
    t,
  ) async {
    await show(t, MemoryLink(fixture(Stage.REVIEW)));

    expect(find.text('任务记录'), findsOneWidget);
    expect(find.text('整理本周进展'), findsWidgets);
    expect(find.byKey(const ValueKey('collaboration')), findsNothing);
    expect(find.byKey(const ValueKey('remote-sessions')), findsNothing);
    expect(find.text('跨设备协作'), findsNothing);
    expect(find.text('跨设备会话'), findsNothing);
    expect(find.text('任务与记录'), findsNothing);

    await t.pumpWidget(const SizedBox.shrink());
  });

  for (final size in [const Size(390, 790), const Size(1320, 860)]) {
    testWidgets(
      'tool access and file approvals bind the visible model at $size',
      (t) async {
        Snapshot setup(Stage? stage) => fixture(stage)
          ..capabilities = HostCapabilities(inference: true, taskTools: true)
          ..apiDefault = true
          ..taskRecipient = TaskRecipient(
            binding: 'initial',
            label: 'https://model.example.test:9443',
            external: true,
          );

        final link = MemoryLink(setup(null));
        await show(t, link, size: size);
        expect(
          find.textContaining('https://model.example.test:9443'),
          findsOneWidget,
        );
        await t.enterText(find.byType(TextField), '帮我计算 42 乘 101');
        final toggle = find.byKey(const ValueKey('use-task-tools'));
        expect(t.widget<SwitchListTile>(toggle).value, isFalse);
        await tap(t, find.text('使用本机工具'));
        await tap(t, find.text('发起任务'));
        final cmd = link.requests.last;
        expect(cmd.operation, Operation.START);
        expect(cmd.expectedRecipient, 'initial');
        expect(cmd.tools.calculation, isTrue);
        expect(cmd.tools.documents, isFalse);
        await t.pumpWidget(const SizedBox());

        final waiting = setup(Stage.WAITING);
        waiting.selected.tools = TaskTools(calculation: true, documents: true);
        final grant = MemoryLink(waiting);
        await show(t, grant, size: size);
        expect(find.textContaining('按需读取的片段'), findsOneWidget);
        expect(find.textContaining('只交给本机模型'), findsNothing);
        await tap(t, find.text('允许本次'));
        expect(grant.requests.last.operation, Operation.APPROVE);
        expect(grant.requests.last.expectedRecipient, 'initial');
        expect(grant.requests.last.hasTools(), isFalse);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());

        final review = setup(Stage.REVIEW);
        review.selected
          ..tools = TaskTools(calculation: true, documents: true)
          ..toolEvents.addAll([
            ToolEvent(
              kind: ToolKind.FIND_IN_DOCUMENT,
              outcome: ToolOutcome.TOOL_SUCCEEDED,
              document: 1,
              attempt: 1,
              created: 100,
            ),
            ToolEvent(
              kind: ToolKind.READ_LINES,
              outcome: ToolOutcome.TOOL_DENIED,
              attempt: 2,
              created: 180,
            ),
          ]);
        review.session = SessionView(
          recentEvents: [
            SessionEvent(
              taskId: 7,
              created: 80,
              kind: SessionEventKind.GRANT_ALLOWED,
            ),
            SessionEvent(
              taskId: 8,
              created: 89,
              kind: SessionEventKind.GRANT_DENIED,
            ),
          ],
        );
        await show(t, MemoryLink(review), size: size);
        if (size.width < 900) {
          await tap(t, find.textContaining('任务详情 · '));
        }
        expect(find.text('查找关键词 · 资料 1 · 完成'), findsOneWidget);
        expect(find.text('按行读取 · 未授权'), findsOneWidget);
        expect(find.textContaining('本机用户批准读取'), findsOneWidget);
        expect(find.textContaining('本机用户拒绝读取'), findsNothing);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'completed task displays a member panel with original draft intact',
    (t) async {
      final view = fixture(Stage.REVIEW);
      const raw =
          '```onagents-panel\n{"type":"table","title":"月度汇总","source":"示例","columns":["月份","总量"],"rows":[["五月",30]]}\n```';
      view.selected.drafts.first.text = raw;
      await show(t, MemoryLink(view));
      expect(find.text('月度汇总'), findsOneWidget);
      expect(find.text('成员标注来源 · 示例'), findsOneWidget);
      expect(find.text('五月'), findsOneWidget);
      expect(view.selected.drafts.first.text, raw);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('older API hosts cannot silently take a file grant', (t) async {
    final waiting = fixture(Stage.WAITING)..apiDefault = true;
    final grant = MemoryLink(waiting);
    await show(t, grant);
    expect(find.textContaining('无法核对模型接口'), findsOneWidget);
    final button = find.ancestor(
      of: find.text('允许本次'),
      matching: find.bySubtype<FilledButton>(),
    );
    expect(t.widget<FilledButton>(button).onPressed, isNull);
    await tap(t, find.text('拒绝'));
    expect(grant.requests.last.operation, Operation.DECLINE);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'initial interaction is opt-in and answers are not file approvals',
    (t) async {
      final input = MemoryLink(fixture(null));
      await show(t, input);
      await t.enterText(find.byType(TextField), '准备一场活动');
      await tap(t, find.text('让 AI 先提问'));
      await tap(t, find.text('发起任务'));
      final start = input.requests.last;
      expect(start.operation, Operation.START);
      expect(start.requestInput, isTrue);
      expect(start.continueFrom, 0);
      expect(start.hasUiEvent(), isFalse);
      await t.pumpWidget(const SizedBox());

      final waiting = fixture(Stage.NEEDS_INPUT);
      waiting.selected.interaction = Interaction(
        surface: UiSurface(
          version: 1,
          id: 'event-7',
          title: '地点',
          actions: ['室内', '户外'],
        ),
      );
      final link = MemoryLink(waiting);
      await show(t, link);
      await tap(t, find.text('户外'));
      final answer = link.requests.last;
      expect(answer.operation, Operation.SUBMIT_INPUT);
      expect(answer.taskId, 7);
      expect(answer.revision, 4);
      expect(answer.uiEvent.surfaceId, 'event-7');
      expect(answer.uiEvent.action, 2);
      expect(
        link.requests.any((c) => c.operation == Operation.APPROVE),
        isFalse,
      );
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final stage in [Stage.ACCEPTED, Stage.CANCELLED]) {
    testWidgets('a continuation binds to the visible $stage turn', (t) async {
      final snapshot = fixture(stage, versions: stage == Stage.ACCEPTED ? 1 : 0)
        ..session = SessionView(
          id: 3,
          latestTask: 7,
          acceptedTurns: 5,
          compactedTurns: 2,
          canContinue: true,
        );
      snapshot.selected.sources.clear();
      final link = MemoryLink(snapshot);
      await show(t, link);
      expect(find.text('继续对话'), findsOneWidget);
      expect(find.textContaining('2 轮已压缩'), findsOneWidget);
      await t.enterText(find.byType(TextField).last, '给出一个例子');
      await t.pumpAndSettle();
      await tap(t, find.text('发送'));
      final cmd = link.requests.last;
      expect(cmd.operation, Operation.START);
      expect(cmd.continueFrom, 7);
      expect(cmd.revision, 4);
      expect(cmd.taskId, 0);
      expect(cmd.requestInput, isFalse);
      expect(cmd.paths, isEmpty);
      expect(cmd.hasTeam(), isFalse);
      await t.pumpWidget(const SizedBox());
    });
  }

  for (final version in [1, 2]) {
    testWidgets(
      'switching an idle v$version Harness requires confirmation and only starts once',
      (t) async {
        final link = MemoryLink(fixture(Stage.ACCEPTED, versions: 1))
          ..legacy = true
          ..legacyVersion = version;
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
        expect(stop.version, version);
        expect(stop.commandId, isNotEmpty);
        expect(stop.expectedActivity, isEmpty);
        expect(link.requests.last.version, protocolVersion);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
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
    final old = Reply(
      version: protocolVersion,
      snapshot: link.snapshot.deepCopy(),
    );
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

  testWidgets('model import grants only the chosen file and fails closed', (
    t,
  ) async {
    const picker = MethodChannel('plugins.flutter.io/file_selector');
    const tools = MethodChannel('dev.looopmax.onagents/scoped-tools.v1');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final link = MemoryLink(fixture(null)..model.stage = InstallStage.MISSING);
    await show(t, link);
    await tap(t, find.text('选择模型'));
    const path = '/tmp/synthetic/model.gguf';
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(picker, (call) async => null);
    messenger.setMockMethodCallHandler(tools, (call) async {
      calls.add(call);
      if (calls.length == 1) {
        throw PlatformException(code: 'denied', message: 'SECRET');
      }
      return Uint8List.fromList([1, 4, 8]);
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(picker, null);
      messenger.setMockMethodCallHandler(tools, null);
    });
    final imports = link.requests.where(
      (c) => c.operation == Operation.IMPORT_MODEL,
    );
    await tap(t, find.text('导入 GGUF'));
    expect(calls, isEmpty);
    messenger.setMockMethodCallHandler(picker, (call) async => [path]);
    await tap(t, find.text('导入 GGUF'));
    expect(imports, isEmpty);
    expect(find.textContaining('重新选择 GGUF'), findsOneWidget);
    expect(find.textContaining('SECRET'), findsNothing);
    await tap(t, find.text('导入 GGUF'));
    expect(calls.map((c) => c.method), ['fileBookmark', 'fileBookmark']);
    expect(calls.map((c) => c.arguments), [path, path]);
    expect(imports.single.text, path);
    expect(imports.single.modelBookmark, [1, 4, 8]);
    await t.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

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
      for (final field in t.widgetList<TextFormField>(
        find.byType(TextFormField),
      )) {
        expect(field.initialValue, isEmpty);
      }
      await t.enterText(find.byType(TextFormField).first, '星禾');
      await t.enterText(find.byType(TextFormField).last, '按用户要求完成任务');
      await t.pumpAndSettle();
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

  testWidgets('no preset team or creation controls on a new task host', (
    t,
  ) async {
    final link = MemoryLink(fixture(null));
    await show(t, link);
    expect(find.text('创建第一个小组'), findsNothing);
    expect(find.byTooltip('新建小组'), findsNothing);
    expect(find.text('已有小组'), findsNothing);
    expect(link.snapshot.teams, isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'a saved team task can still be accepted without reconfiguration',
    (t) async {
      final view = fixture(Stage.REVIEW);
      final group = savedTeam(view.member);
      view.teams.add(group);
      view.pendingByTeam[group.id] = view.selected.row.id;
      view.selected.team = group;
      view.selected.row.teamId = group.id;
      final link = MemoryLink(view);
      await show(t, link);
      await tap(t, find.text('验收 v1'));
      expect(link.requests.last.operation, Operation.ACCEPT);
      expect(link.requests.last.draftVersion, 1);
      expect(
        link.requests.any((c) => c.operation == Operation.SAVE_TEAM),
        isFalse,
      );
      expect(find.text('已验收的成果'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('team and individual composers keep distinct unsent goals', (
    t,
  ) async {
    final link = MemoryLink(fixture(null));
    link.snapshot.teams.add(savedTeam(link.snapshot.member));
    await show(t, link);
    await t.enterText(find.byType(TextField), '留给个人的未发草稿');
    await tap(t, find.byTooltip('编辑协作小组'));
    await tap(t, find.text('保存配置'));
    expect(link.requests.last.operation, Operation.SAVE_TEAM);
    expect(find.textContaining('想让协作小组'), findsOneWidget);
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
      final team = savedTeam(link.snapshot.member)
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
      final group = savedTeam(view.member);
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
      await t.enterText(find.byType(TextField), '整理三点想法');
      await t.pumpAndSettle();
      await tap(t, find.text('发起任务'));
      expect(link.requests.last.operation, Operation.START);
      expect(link.requests.last.text, '整理三点想法');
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
