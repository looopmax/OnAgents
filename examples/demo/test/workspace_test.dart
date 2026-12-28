import 'package:flutter/material.dart' hide Action;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_demo/onagents_demo.dart';
import 'package:onagents_demo_app/main.dart';
import 'package:onagents_demo_app/session.dart';

Future<Session> launch(
  WidgetTester tester, {
  double width = 1320,
  double height = 860,
  Session? session,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final s =
      session ??
      Session(engine: DemoEngine(interval: const Duration(milliseconds: 10)));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sessionProvider.overrideWith((_) => s)],
      child: const OnAgents(),
    ),
  );
  await tester.pumpAndSettle();
  expect(s.online, isTrue);
  return s;
}

Future<void> tap(WidgetTester tester, Finder f) async {
  expect(f, findsWidgets);
  await tester.ensureVisible(f.first);
  await tester.pumpAndSettle();
  await tester.tap(f.first);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'a phone opens the device example directly and shows the selected role',
    (t) async {
      await launch(t, width: 384, height: 611);
      await tap(t, find.byTooltip('多设备协作示例'));
      expect(find.text('书房工作站'), findsOneWidget);
      await tap(t, find.byKey(const ValueKey('device-example-2')));
      final note = find.textContaining('原件保留在这台电脑');
      expect(note, findsOneWidget);
      expect(
        t.getBottomLeft(note).dy,
        lessThanOrEqualTo(t.getBottomLeft(find.byType(Dialog)).dy),
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'desktop weekly group approves, inspects evidence and accepts only the latest revision',
    (t) async {
      final s = await launch(t);
      expect(find.text('项目周报组'), findsWidgets);
      await tap(t, find.text('允许本次'));
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      await tap(t, find.text('成员讨论 · 2 条'));
      expect(find.textContaining('哪个是实际日期'), findsOneWidget);
      await tap(t, find.text('查看周报 v1'));
      await tap(t, find.textContaining('发布记录.md'));
      expect(find.text(sources[1].quote), findsOneWidget);
      await tap(t, find.text('要求修改'));
      await tap(t, find.text('提交修改'));
      await tap(t, find.text('查看周报 v2'));
      await tap(t, find.text('与上版对比'));
      expect(find.text('本次调整'), findsOneWidget);
      await tap(t, find.text('v1'));
      expect(find.text('验收此版'), findsNothing);
      await tap(t, find.text('v2'));
      await tap(t, find.text('验收此版'));
      expect(s.workspace!.rooms.first.current!.phase, Phase.ACCEPTED);
      expect(s.workspace!.rooms.first.current!.reports, hasLength(2));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'narrow layout denies access, selects a subset and can stop the task',
    (t) async {
      final s = await launch(t, width: 390, height: 844);
      await tap(t, find.text('拒绝'));
      expect(s.workspace!.rooms.first.current!.sources, isEmpty);
      await tap(t, find.text('重新申请'));
      await tap(t, find.text('调整范围'));
      await tap(t, find.text(sources[1].name));
      await tap(t, find.text('允许本次'));
      expect(s.workspace!.rooms.first.current!.sources, [1, 3]);
      await tap(t, find.byTooltip('任务详情'));
      await tap(t, find.text('取消任务'));
      await tap(t, find.text('确认取消'));
      expect(s.workspace!.rooms.first.current!.phase, Phase.CANCELLED);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('expanded request keeps scope and approval together on a phone', (
    t,
  ) async {
    final s = await launch(t, width: 390, height: 844);
    await t.tap(find.text('调整范围'));
    await t.pumpAndSettle();
    expect(find.text(sources.last.name).hitTestable(), findsOneWidget);
    expect(find.text('允许本次').hitTestable(), findsOneWidget);
    await t.tap(find.text(sources[1].name));
    await t.pumpAndSettle();
    expect(find.textContaining('已选 2/3'), findsOneWidget);
    await tap(t, find.byTooltip('切换会话'));
    await tap(t, find.text('灵感研究所'));
    await tap(t, find.byTooltip('切换会话'));
    await tap(t, find.text('项目周报组'));
    expect(find.textContaining('已选 2/3'), findsOneWidget);
    await tap(t, find.text('允许本次'));
    expect(s.workspace!.rooms.first.current!.sources, [1, 3]);
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(s.workspace!.rooms.first.current!.phase, Phase.REVIEW);
  });

  testWidgets(
    'drawer makes pending tasks and preferences accessible on a phone',
    (t) async {
      await launch(t, width: 375, height: 740);
      await tap(t, find.byTooltip('切换会话'));
      await tap(t, find.text('待我处理'));
      expect(find.text(defaultGoal), findsWidgets);
      await tap(t, find.byTooltip('关闭'));
      await tap(t, find.byTooltip('切换会话'));
      await tap(t, find.byTooltip('设置'));
      expect(find.text('模拟断线'), findsOneWidget);
    },
  );

  testWidgets(
    'keyboard changes rooms without losing drafts or selected sources',
    (t) async {
      await launch(t);
      await tap(t, find.text('调整范围'));
      await tap(t, find.text(sources[0].name));
      await t.enterText(find.byKey(const Key('composer')), '未发送的周报建议');
      Future<void> switchTo(LogicalKeyboardKey key) async {
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await t.sendKeyEvent(key);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await t.pumpAndSettle();
      }

      await switchTo(LogicalKeyboardKey.digit2);
      expect(find.text('试做项目周报'), findsOneWidget);
      expect(find.text('未发送的周报建议'), findsNothing);
      await switchTo(LogicalKeyboardKey.digit1);
      expect(find.text('资料读取申请'), findsOneWidget);
      expect(find.text('未发送的周报建议'), findsOneWidget);
      expect(find.textContaining('已选 2/3'), findsOneWidget);
    },
  );

  testWidgets(
    'foreground reloads remote changes and honors manual disconnect',
    (t) async {
      final engine = DemoEngine();
      addTearDown(engine.dispose);
      final remote = Session(
        endpoint: 'wss://test.invalid/demo',
        connectRemote: (_, {String certificate = ''}) => LocalLink(engine),
      );
      await launch(t, width: 390, height: 844, session: remote);
      Future<void> lifecycle(List<AppLifecycleState> states) async {
        for (final state in states) {
          t.binding.handleAppLifecycleStateChanged(state);
          await t.pump();
        }
      }

      const sleep = [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ];
      const wake = [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ];
      final r = remote.workspace!.rooms.first;
      await lifecycle(sleep);
      expect(remote.ready, isFalse);
      expect(remote.submit(Action.APPROVE, room: r, files: [1]), isFalse);
      final task = r.current!;
      engine.dispatch(
        ClientCommand(
          protocolVersion: wireVersion,
          commandId: 'another-client',
          action: Action.DENY,
          roomId: r.spec.id,
          taskId: task.id,
          revision: task.revision,
        ),
      );
      await lifecycle(wake);
      await t.pumpAndSettle();
      expect(remote.ready, isTrue);
      expect(remote.workspace!.rooms.first.current!.phase, Phase.DECLINED);
      expect(find.text('重新申请'), findsOneWidget);
      remote.disconnect();
      await lifecycle(sleep);
      await lifecycle(wake);
      expect(remote.status, Connection.offline);
    },
  );

  testWidgets(
    'mobile report tile opens references and brings revision controls into view',
    (t) async {
      await launch(t, width: 375, height: 730);
      await tap(t, find.text('允许本次'));
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      expect(find.textContaining('3 份出处'), findsOneWidget);
      await tap(t, find.text('打开项目周报 v1'));
      expect(find.text('验收此版').hitTestable(), findsOneWidget);
      expect(find.text('要求修改').hitTestable(), findsOneWidget);
      await tap(t, find.text('要求修改'));
      await t.pumpAndSettle();
      expect(find.text('提交修改').hitTestable(), findsOneWidget);
      await t.tap(find.text('提交修改'));
      await t.pumpAndSettle();
      expect(find.text('打开项目周报 v2'), findsOneWidget);
    },
  );

  testWidgets('landscape keeps the authorization scope and actions visible', (
    t,
  ) async {
    await launch(t, width: 635, height: 360);
    expect(find.text('资料读取申请').hitTestable(), findsOneWidget);
    expect(find.text('调整范围').hitTestable(), findsOneWidget);
    expect(find.textContaining('共享摘要').hitTestable(), findsOneWidget);
    expect(find.text('允许本次').hitTestable(), findsOneWidget);
    expect(find.byTooltip('发起任务').hitTestable(), findsOneWidget);
    expect(find.byTooltip('提及成员').hitTestable(), findsOneWidget);
  });

  testWidgets('a short landscape keyboard leaves report controls scrollable', (
    t,
  ) async {
    await launch(t, width: 740, height: 360);
    await tap(t, find.text('允许本次'));
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    await tap(t, find.text('打开项目周报 v1'));
    expect(find.text('本周进展').hitTestable(), findsOneWidget);
    expect(find.text('验收此版').hitTestable(), findsOneWidget);
    await tap(t, find.text('要求修改'));
    t.platformDispatcher.textScaleFactorTestValue = 1.35;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    t.view.viewInsets = const FakeViewPadding(bottom: 152);
    addTearDown(t.view.resetViewInsets);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField), '精简本周进展');
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await tap(t, find.text('提交修改'));
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    expect(find.text('打开项目周报 v2'), findsOneWidget);
  });

  testWidgets(
    'declined sources remain explicitly skipped in the task history',
    (t) async {
      await launch(t);
      await tap(t, find.text('拒绝'));
      await tap(t, find.text('带缺口提交'));
      expect(find.text('跳过资料读取'), findsOneWidget);
      expect(find.text('标注资料缺口'), findsOneWidget);
      expect(find.text('没有可引用的资料'), findsOneWidget);
      await tap(t, find.text('打开项目周报 v1'));
      expect(find.text('本版没有获准引用的资料。'), findsOneWidget);
      expect(find.textContaining('周五正式上线'), findsNothing);
    },
  );

  testWidgets('disconnect never queues an approval and preserves the draft', (
    t,
  ) async {
    final s = await launch(t);
    await t.enterText(find.byKey(const Key('composer')), '待编辑');
    await tap(t, find.byTooltip('设置'));
    await tap(t, find.text('模拟断线'));
    expect(s.online, isFalse);
    expect(
      s.submit(
        Action.APPROVE,
        room: s.workspace!.rooms.first,
        files: [1, 2, 3],
      ),
      isFalse,
    );
    await tap(t, find.text('重新连接'));
    expect(s.online, isTrue);
    expect(s.workspace!.rooms.first.current!.phase, Phase.REQUESTED);
    expect(find.text('待编辑'), findsOneWidget);
  });

  testWidgets(
    'create a member, send a direct message and launch a new group task',
    (t) async {
      final s = await launch(t);
      await tap(t, find.byTooltip('添加智能体'));
      await t.enterText(find.byType(TextFormField).first, '桃子');
      await t.enterText(find.byType(TextFormField).at(1), '记录员');
      await tap(t, find.text('创建并打开对话'));
      expect(find.text('试做项目周报'), findsOneWidget);
      await t.enterText(find.byKey(const Key('composer')), '你好');
      await tap(t, find.byTooltip('发送消息'));
      expect(s.workspace!.rooms.last.current, isNull);
      expect(find.text('你好'), findsOneWidget);
      await tap(t, find.byTooltip('新建群聊'));
      await t.enterText(find.byType(TextFormField).first, '新项目');
      await tap(t, find.byType(Checkbox).first);
      await tap(t, find.byType(Checkbox).last);
      await tap(t, find.text('创建群聊'));
      expect(s.workspace!.rooms.last.spec.name, '新项目');
      await tap(t, find.text('试做项目周报'));
      await tap(t, find.text('开始任务'));
      expect(s.workspace!.rooms.last.current!.phase, Phase.REQUESTED);
    },
  );

  for (final size in [
    const Size(320, 568),
    const Size(740, 360),
    const Size(768, 1024),
    const Size(1150, 740),
  ]) {
    testWidgets('layout at $size, large text and keyboard', (t) async {
      await launch(t, width: size.width, height: size.height);
      expect(t.takeException(), isNull);
      t.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      t.view.viewInsets = FakeViewPadding(bottom: size.height * .43);
      addTearDown(t.view.resetViewInsets);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
}
