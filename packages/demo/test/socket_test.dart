import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:onagents_demo/onagents_demo.dart';
import 'package:onagents_demo/server.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  DemoServer? server;
  late String url, cert;
  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('onagents-');
    final pem = '${tmp.path}/cert.pem', key = '${tmp.path}/key.pem';
    // Use a short-lived local CA as the trust anchor and a separate server
    // certificate with explicit key usage on all platforms.
    // No fixture is added to the user's Keychain.
    // LibreSSL can inherit conflicting extensions from a runner's default
    // configuration. Keep both profiles isolated from the build machine.
    final config = File('${tmp.path}/openssl.cnf');
    await config.writeAsString("""
[req]
distinguished_name = subject
prompt = no
[subject]
CN = localhost
[root]
basicConstraints = critical,CA:TRUE,pathlen:0
keyUsage = critical,keyCertSign,cRLSign
subjectKeyIdentifier = hash
[server]
basicConstraints = critical,CA:FALSE
subjectAltName = DNS:localhost
extendedKeyUsage = serverAuth
keyUsage = critical,digitalSignature,keyEncipherment
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid:always
""");
    Future<void> issue(List<String> args) async {
      final result = await Process.run(
        'openssl',
        args,
        workingDirectory: tmp.path,
        environment: {'OPENSSL_CONF': config.path},
      );
      if (result.exitCode != 0) fail(result.stderr.toString());
    }

    await issue([
      'req',
      '-x509',
      '-newkey',
      'rsa:2048',
      '-nodes',
      '-sha256',
      '-days',
      '1',
      '-subj',
      '/CN=OnAgents WSS Test CA',
      '-config',
      config.path,
      '-extensions',
      'root',
      '-set_serial',
      '1',
      '-keyout',
      'ca.key',
      '-out',
      'ca.pem',
    ]);
    await issue([
      'req',
      '-new',
      '-newkey',
      'rsa:2048',
      '-nodes',
      '-sha256',
      '-config',
      config.path,
      '-subj',
      '/CN=localhost',
      '-keyout',
      key,
      '-out',
      'server.csr',
    ]);
    await issue([
      'x509',
      '-req',
      '-in',
      'server.csr',
      '-CA',
      'ca.pem',
      '-CAkey',
      'ca.key',
      '-set_serial',
      '2',
      '-out',
      pem,
      '-days',
      '1',
      '-sha256',
      '-extfile',
      config.path,
      '-extensions',
      'server',
    ]);
    await issue(['verify', '-purpose', 'sslserver', '-CAfile', 'ca.pem', pem]);
    if (Platform.isMacOS) {
      // Exercise the native TLS policy without consulting or changing the
      // login Keychain. This also diagnoses an invalid fixture before WSS.
      final check = await Process.run('/usr/bin/security', [
        'verify-cert',
        '-N',
        '-L',
        '-p',
        'ssl',
        '-n',
        'localhost',
        '-c',
        pem,
        '-r',
        '${tmp.path}/ca.pem',
      ]);
      if (check.exitCode != 0) {
        fail('localhost certificate: ${check.stdout} ${check.stderr}');
      }
    }
    final der = await Process.run(
      'openssl',
      ['x509', '-in', '${tmp.path}/ca.pem', '-outform', 'DER'],
      environment: {'OPENSSL_CONF': config.path},
      stdoutEncoding: null,
    );
    if (der.exitCode != 0) fail(der.stderr.toString());
    cert = base64Encode(der.stdout as List<int>);
    server = await DemoServer.start(
      cert: pem,
      key: key,
      interval: const Duration(milliseconds: 1),
    );
    // Keep the listener on IPv4 loopback. Use a DNS SAN for the TLS identity
    // so the same host name reaches the native trust policy on every runner.
    url = 'wss://localhost:${server!.port}/demo';
  });
  tearDownAll(() async {
    await server?.close();
    await tmp.delete(recursive: true);
  });
  test('reject unsupported protocol and insecure transports', () async {
    expect(() => checkVersion(2), throwsFormatException);
    await expectLater(
      secureLink('ws://127.0.0.1').connect(),
      throwsFormatException,
    );
    final untrusted = secureLink(url);
    await expectLater(untrusted.connect(), throwsA(isA<HandshakeException>()));
    await untrusted.close();
    final wrongHost = secureLink(
      'wss://127.0.0.1:${server!.port}/demo',
      certificate: cert,
    );
    await expectLater(wrongHost.connect(), throwsA(isA<HandshakeException>()));
    await wrongHost.close();
  });
  test(
    'two WSS clients see one decision and can recover a missed delivery',
    () async {
      final a = secureLink(url, certificate: cert);
      final b = secureLink(url, certificate: cert);
      final first = a.frames.asBroadcastStream();
      final second = b.frames.asBroadcastStream();
      final before = first.first;
      final other = second.first;
      await Future.wait([a.connect(), b.connect()]);
      final task = (await before).snapshot.rooms.first.current!;
      expect((await other).snapshot.rooms.first.current!.id, task.id);
      final approve = ClientCommand(
        protocolVersion: wireVersion,
        commandId: 'approve',
        action: Action.APPROVE,
        roomId: 'weekly',
        taskId: task.id,
        revision: task.revision,
        sources: [1, 2, 3],
      );
      final run = first.firstWhere((e) => e.commandId == 'approve');
      final remote = second.firstWhere(
        (e) =>
            e.hasSnapshot() &&
            e.snapshot.rooms.first.current!.phase == Phase.RUNNING,
      );
      final fragment = second.firstWhere((e) => e.hasDelta());
      final review = first.firstWhere(
        (e) =>
            e.hasSnapshot() &&
            e.snapshot.rooms.first.current!.phase == Phase.REVIEW,
      );
      a.send(approve);
      expect((await run).error, isEmpty);
      expect((await remote).snapshot.rooms.first.current!.sources, [1, 2, 3]);
      expect((await fragment).delta.roomId, 'weekly');
      await b.close();
      final updated = (await review).snapshot.rooms.first.current!;
      final c = secureLink(url, certificate: cert);
      final reconnected = c.frames.asBroadcastStream();
      final recovered = reconnected.first;
      await c.connect();
      expect(
        (await recovered).snapshot.rooms.first.current!.reports,
        hasLength(1),
      );
      final stale = reconnected.firstWhere((e) => e.commandId == 'late');
      c.send(approve.deepCopy()..commandId = 'late');
      expect((await stale).error, isNotEmpty);
      final success = first.firstWhere(
        (e) =>
            e.hasSnapshot() &&
            e.snapshot.rooms.first.current!.phase == Phase.ACCEPTED,
      );
      c.send(
        ClientCommand(
          protocolVersion: wireVersion,
          commandId: 'accept',
          action: Action.ACCEPT,
          taskId: task.id,
          roomId: 'weekly',
          revision: updated.revision,
          artifactVersion: 1,
        ),
      );
      expect(
        (await success).snapshot.rooms.first.current!.reports,
        hasLength(1),
      );
      await Future.wait([a.close(), c.close()]);
    },
    timeout: Timeout(const Duration(seconds: 12)),
  );
}
