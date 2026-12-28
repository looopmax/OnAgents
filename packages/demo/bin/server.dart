import 'dart:io';
import 'package:onagents_demo/server.dart';

Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln('Usage: dart run bin/server.dart <cert.pem> <key.pem>');
    exitCode = 64;
    return;
  }
  final address = Platform.environment['DEMO_BIND'] ?? '127.0.0.1';
  final port = int.parse(Platform.environment['DEMO_PORT'] ?? '9443');
  final server = await DemoServer.start(
    cert: args.first,
    key: args.last,
    address: address,
    port: port,
  );
  stdout.writeln(
    'Synthetic shared workspace only · wss://$address:${server.port}/demo',
  );
}
