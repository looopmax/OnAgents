// Driver for the line-delimited JSON protocol in account_cluster.py.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

class ClusterDriver {
  ClusterDriver(
    this.process, {
    this.commandTimeout = const Duration(seconds: 30),
    this.tearDown,
  }) : _input = StreamIterator(
         process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
       ),
       _errors = process.stderr.listen(stderr.add);

  final Process process;
  final Duration commandTimeout;
  final Future<void> Function()? tearDown;
  final StreamIterator<String> _input;
  final StreamSubscription<List<int>> _errors;

  Future<dynamic> _read(Duration limit, String phase) async {
    final hasLine = await _input.moveNext().timeout(
      limit,
      onTimeout: () => throw TimeoutException('cluster $phase', limit),
    );
    if (!hasLine) throw StateError('cluster stopped during $phase');
    return jsonDecode(_input.current);
  }

  Future<dynamic> request(Map<String, dynamic> command) async {
    process.stdin.writeln(jsonEncode(command));
    await process.stdin.flush();
    return _read(commandTimeout, 'command ${command["action"]}');
  }

  Future<void> run(Future<void> Function(Map<String, dynamic>) exercise) async {
    var completed = false;
    try {
      // Two loopback services plus up to three sequential Host starts,
      // each of which has its own 12 s socket deadline.
      final info = await _read(const Duration(seconds: 75), 'startup');
      await exercise(info as Map<String, dynamic>);
      completed = true;
    } finally {
      try {
        await Future<void>.sync(() => tearDown?.call()).whenComplete(_stop);
      } catch (error) {
        if (completed) rethrow;
        // Preserve the original startup or scenario failure and its stack.
        stderr.writeln('Additional cluster cleanup failure: $error');
      }
    }
  }

  Future<void> _stop() async {
    try {
      // EOF requests a graceful shutdown. Keep stdout open for a late reply.
      await process.stdin.close();
      final code = await process.exitCode.timeout(
        const Duration(seconds: 20),
        onTimeout: () {
          process.kill();
          throw TimeoutException('cluster shutdown');
        },
      );
      if (code != 0) throw StateError('cluster exited with $code');
    } finally {
      await _input.cancel();
      await _errors.cancel();
    }
  }
}
