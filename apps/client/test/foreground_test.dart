import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/main.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'fake_auth.dart';

class _Workspace extends ForegroundTransport {
  int starts = 0;
  final calls = <Operation>[];

  @override
  Future<void> start() async => starts++;

  @override
  Future<Uint8List> exchange(Uint8List body) async {
    final command = Command.fromBuffer(body);
    calls.add(command.operation);
    if (command.operation == Operation.STOP_HOST) {
      return Reply(version: protocolVersion, stopping: true).writeToBuffer();
    }
    return Reply(
      version: protocolVersion,
      snapshot: Snapshot(
        device: DeviceProfile(
          name: '随身设备',
          platform: 'Android',
          architecture: 'aarch64',
        ),
        member: Member(name: '青禾', instructions: '审阅'),
      ),
    ).writeToBuffer();
  }
}

void main() {
  for (final width in [320.0, 860.0]) {
    testWidgets(
      'foreground workspace at width $width respects visibility and stop',
      (tester) async {
        tester.view.physicalSize = Size(width, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final host = _Workspace();
        Future<void> state(AppLifecycleState value) async {
          tester.binding.handleAppLifecycleStateChanged(value);
          await tester.pump();
        }

        await state(AppLifecycleState.resumed);
        await tester.pumpWidget(OnAgents(transport: host, auth: FakeAuth()));
        await tester.pumpAndSettle();
        expect(find.textContaining('随身设备 · Android'), findsWidgets);
        expect(find.text('编辑成员'), findsOneWidget);
        expect(find.text('本地模型'), findsNothing);
        expect(find.text('选择模型'), findsNothing);
        expect(find.text('新任务'), findsNothing);
        await tester.pump(const Duration(minutes: 1));
        await state(AppLifecycleState.inactive);
        await state(AppLifecycleState.resumed);
        expect(host.calls, [Operation.SYNC]);
        await state(AppLifecycleState.hidden);
        await state(AppLifecycleState.paused);
        await state(AppLifecycleState.hidden);
        // The app is visible in split screen while another window has focus.
        await state(AppLifecycleState.inactive);
        await tester.pumpAndSettle();
        expect(host.calls, [Operation.SYNC, Operation.SYNC]);
        expect(find.text('编辑成员'), findsOneWidget);
        await state(AppLifecycleState.resumed);
        await tester.pumpAndSettle();
        expect(host.calls, [Operation.SYNC, Operation.SYNC]);
        await tester.tap(find.byTooltip('停止本机服务'));
        await tester.pumpAndSettle();
        expect(find.textContaining('关闭窗口'), findsNothing);
        await tester.tap(find.text('停止服务'));
        await tester.pumpAndSettle();
        expect(find.text('本机服务已停止'), findsOneWidget);
        expect(find.text('创建成员'), findsNothing);
        expect(find.text('成员已保存'), findsNothing);
        await state(AppLifecycleState.paused);
        await state(AppLifecycleState.resumed);
        await tester.pumpAndSettle();
        expect(host.starts, 0);
        expect(host.calls.last, Operation.STOP_HOST);
        await tester.ensureVisible(find.text('重新启动'));
        await tester.tap(find.text('重新启动'));
        await tester.pumpAndSettle();
        expect(host.starts, 1);
        expect(host.calls.last, Operation.SYNC);
        expect(find.text('编辑成员'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        await state(AppLifecycleState.hidden);
        await state(AppLifecycleState.resumed);
        expect(host.calls, [
          Operation.SYNC,
          Operation.SYNC,
          Operation.STOP_HOST,
          Operation.SYNC,
        ]);
      },
    );
  }
}
