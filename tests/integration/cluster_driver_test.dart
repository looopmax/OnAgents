import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'cluster_driver.dart';

Future<Process> fixture(String onClose) => Process.start('python3', [
  '-u',
  '-c',
  'import sys\nprint("{}")\nsys.stdin.read()\n$onClose',
]);

void main() {
  test('a late reply during shutdown preserves the command timeout', () async {
    // The child will only write its reply when the driver sends EOF.
    final child = await fixture('print("true")');
    final driver = ClusterDriver(
      child,
      commandTimeout: const Duration(milliseconds: 20),
    );
    await expectLater(
      driver.run((_) async {
        await driver.request({'action': 'held'});
      }),
      throwsA(
        isA<TimeoutException>().having(
          (e) => e.message,
          'phase',
          'cluster command held',
        ),
      ),
    );
    expect(await child.exitCode, 0);
  });

  test(
    'a secondary shutdown error cannot replace a scenario failure',
    () async {
      final driver = ClusterDriver(await fixture('sys.exit(9)'));
      final original = StateError('scenario failure');
      await expectLater(
        driver.run((_) async => throw original),
        throwsA(same(original)),
      );
    },
  );

  test('a nonzero exit after a successful scenario still fails', () async {
    final driver = ClusterDriver(await fixture('sys.exit(9)'));
    await expectLater(
      driver.run((_) async {}),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          'cluster exited with 9',
        ),
      ),
    );
  });
}
