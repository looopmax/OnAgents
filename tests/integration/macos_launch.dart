// IPC driver for tool/check_macos_launch.py. No real provider or login.
import 'dart:io';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'device_naming_smoke.dart' show systemComputerName;
import 'smoke_support.dart';

Future<void> main(List<String> args) async {
  final socket = args[0];
  final marker = File(args[1]);
  if (args[2] == 'start') {
    final ready = await waitForFixtureProvider(socket, args[3]);
    check(
      ready.snapshot.device.name == await systemComputerName(),
      'sandboxed Host did not use the system sharing name',
    );
    log('PASS  sandboxed Host matches scutil ComputerName');
    final binding = ready.snapshot.taskRecipient.binding;
    await ok(
      socket,
      command(
        Operation.SAVE_MEMBER,
        member: Member(name: '本机测试员', instructions: '简短回答。'),
      ),
    );
    final task = selected(
      await ok(
        socket,
        command(
          Operation.START,
          text: '在界面暂停期间确认这条测试记录。',
          expectedRecipient: binding,
        ),
      ),
    );
    check(
      task.row.stage == Stage.RUNNING,
      'expected running task: ${task.row.stage}',
    );
    marker.writeAsStringSync(task.row.id.toString());
    return;
  }
  final taskId = int.parse(marker.readAsStringSync());
  final result = selected(
    await waitFor(socket, (r) {
      final task = r.snapshot.selected;
      return task.row.id == taskId && task.row.stage == Stage.REVIEW;
    }, 'same task ready for review'),
  );
  check(
    result.attempts == 1 &&
        result.drafts.length == 1 &&
        result.drafts.single.text == 'mac-launch · 第 1 次回复',
    'unexpected draft',
  );
  log('task $taskId, one attempt, one exact reply');
}
