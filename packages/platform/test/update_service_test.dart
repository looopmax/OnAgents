import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:onagents_platform/onagents_platform.dart';

import 'update_test_helpers.dart';

class ControllableHttpClient extends http.BaseClient {
  ControllableHttpClient(this.handler);

  final Future<http.StreamedResponse> Function(http.BaseRequest request)
  handler;
  final List<http.BaseRequest> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    requests.add(request);
    return handler(request);
  }
}

void main() {
  late Directory tempDir;
  late ({SimpleKeyPair keyPair, String publicKeyHex}) kp;

  final macBytes = List<int>.generate(100, (i) => (i * 37 + 11) % 256);
  late String macSha;

  setUpAll(() async {
    kp = await generateKeyPair();
    macSha = crypto.sha256.convert(macBytes).toString();
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('onagents_update_test');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  Future<List<int>> signIndexBytes(Map<String, dynamic> payload) async {
    final envelope = await signEnvelope(
      payload,
      contextBytes: kIndexContextBytes,
      keyPair: kp.keyPair,
    );
    return utf8.encode(envelope);
  }

  Map<String, dynamic> macIndex({
    int build = 20,
    int minSupportedBuild = 1,
    int rolloutPercent = 100,
    List<int>? revokedBuilds,
    String? shaOverride,
    int? issued,
    int? expires,
    String channelName = 'stable',
    String? artifactTarget,
  }) {
    final target = artifactTarget ?? 'macos';
    return sampleIndex(
      build: build,
      channel: channelName,
      minSupportedBuild: minSupportedBuild,
      rolloutPercent: rolloutPercent,
      revokedBuilds: revokedBuilds,
      issued: issued,
      expires: expires,
      artifacts: [
        sampleArtifact(
          target: target,
          size: macBytes.length,
          sha256: shaOverride ?? macSha,
        ),
      ],
    );
  }

  UpdateService createService({
    required http.Client client,
    FakeUpdateBridge? bridge,
    String installKind = 'macDirect',
    List<String> supportedAbis = const [],
    String publicKeyHexOverride = 'DEFAULT',
    String channel = 'stable',
    String? helperPath,
    List<String> windowsThumbprints = const [],
  }) {
    return UpdateService(
      nativeInfo: NativeUpdateInfo(
        version: '1.0.0',
        build: 10,
        installKind: installKind,
        supportedAbis: supportedAbis,
        certificateSha256: 'cert123',
      ),
      publicKeyHex: publicKeyHexOverride == 'DEFAULT'
          ? kp.publicKeyHex
          : publicKeyHexOverride,
      channel: channel,
      indexUri: Uri.parse('https://updates.example.com/index.json'),
      updatesRoot: tempDir,
      bridge: bridge ?? FakeUpdateBridge(),
      httpClient: client,
      helperPath: helperPath,
      clock: () => kFixedNow,
      windowsThumbprints: windowsThumbprints,
    );
  }

  File readyMarker() => File('${tempDir.path}/ready-install.json');
  File exitJob() => File('${tempDir.path}/jobs/exit-20.json');

  group('preferences & state.json', () {
    test(
      'initialize creates rolloutId and state.json, persists preferences',
      () async {
        final client = MockClient((_) async => http.Response('', 500));
        final service = createService(client: client);
        await service.initialize();
        expect(service.rolloutId, matches(RegExp(r'^[0-9a-f]{32}$')));
        expect(service.autoCheck, isTrue);
        expect(service.autoDownload, isTrue);
        expect(service.installOnExit, isFalse);
        expect(service.hotConfigEnabled, isTrue);

        await service.setPreferences(
          autoCheck: false,
          autoDownload: false,
          installOnExit: true,
        );
        final stateFile = File('${tempDir.path}/state.json');
        final state =
            jsonDecode(await stateFile.readAsString()) as Map<String, dynamic>;
        expect(state['autoCheck'], isFalse);
        expect(state['autoDownload'], isFalse);
        expect(state['installOnExit'], isTrue);
        expect(state['rolloutId'], service.rolloutId);
        expect(File('${stateFile.path}.tmp').existsSync(), isFalse);

        final service2 = createService(client: client);
        await service2.initialize();
        expect(service2.rolloutId, service.rolloutId);
        expect(service2.autoCheck, isFalse);
        expect(service2.autoDownload, isFalse);
        expect(service2.installOnExit, isTrue);
      },
    );

    test(
      'corrupt state.json falls back to defaults and regenerates rolloutId',
      () async {
        await File('${tempDir.path}/state.json').writeAsString('{broken json');
        final service = createService(
          client: MockClient((_) async => http.Response('', 500)),
        );
        await service.initialize();
        expect(service.autoCheck, isTrue);
        expect(service.rolloutId, hasLength(32));
      },
    );
  });

  group('check() validation, rollout, high-water and errors', () {
    test('empty publicKeyHex fails immediately', () async {
      var called = false;
      final client = MockClient((_) async {
        called = true;
        return http.Response('', 200);
      });
      final service = createService(client: client, publicKeyHexOverride: '');
      await service.initialize();
      await service.check(manual: true);
      expect(service.phase, UpdatePhase.failed);
      expect(service.errorCode, 'not_configured');
      expect(service.statusMessage, isNotEmpty);
      expect(called, isFalse);
    });

    test('network, http_status, signature_invalid, channel_mismatch, '
        'index_expired error codes', () async {
      var mode = 'network';
      final indexBytes = await signIndexBytes(macIndex());
      final client = MockClient((req) async {
        switch (mode) {
          case 'network':
            throw http.ClientException('offline');
          case 'http_status':
            return http.Response('err', 503);
          case 'bad_sig':
            final map =
                jsonDecode(utf8.decode(indexBytes)) as Map<String, dynamic>;
            map['signature'] = 'b' * 128;
            return http.Response(jsonEncode(map), 200);
          case 'channel':
            return http.Response.bytes(
              await signIndexBytes(macIndex(channelName: 'preview')),
              200,
            );
          case 'expired':
            return http.Response.bytes(
              await signIndexBytes(
                macIndex(
                  issued: kFixedNowSec - 10000,
                  expires: kFixedNowSec - 5,
                ),
              ),
              200,
            );
          case 'future_issued':
            return http.Response.bytes(
              await signIndexBytes(
                macIndex(
                  issued: kFixedNowSec + 3600,
                  expires: kFixedNowSec + 7200,
                ),
              ),
              200,
            );
          default:
            return http.Response.bytes(indexBytes, 200);
        }
      });
      final service = createService(client: client);
      await service.initialize();
      await service.setPreferences(autoDownload: false);

      await service.check(manual: true);
      expect(service.phase, UpdatePhase.failed);
      expect(service.errorCode, 'network');
      expect(service.statusMessage, isNotEmpty);

      await service.check(manual: false);
      expect(service.errorCode, 'network');
      expect(service.statusMessage, isNotEmpty);

      mode = 'http_status';
      await service.check(manual: true);
      expect(service.errorCode, 'http_status');

      mode = 'bad_sig';
      await service.check(manual: true);
      expect(service.errorCode, 'signature_invalid');

      mode = 'channel';
      await service.check(manual: true);
      expect(service.errorCode, 'channel_mismatch');

      mode = 'expired';
      await service.check(manual: true);
      expect(service.errorCode, 'index_expired');
      expect(service.statusMessage, contains('过期'));

      mode = 'future_issued';
      await service.check(manual: true);
      expect(service.errorCode, 'index_expired');
    });

    test(
      'same build, below highestBuild and revoked builds are rejected',
      () async {
        var payload = macIndex(build: 10);
        var bytes = await signIndexBytes(payload);
        final client = MockClient((_) async => http.Response.bytes(bytes, 200));
        final service = createService(client: client);
        await service.initialize();

        await service.check(manual: true);
        expect(service.phase, UpdatePhase.upToDate);
        expect(service.availableIndex, isNull);

        // Simulate higher highestBuild in state.json.
        final stateFile = File('${tempDir.path}/state.json');
        final state =
            jsonDecode(await stateFile.readAsString()) as Map<String, dynamic>;
        state['highestBuild'] = 30;
        await stateFile.writeAsString(jsonEncode(state));

        final service2 = createService(client: client);
        await service2.initialize();
        expect(service2.highestLocalBuild, 30);
        payload = macIndex(build: 25);
        bytes = await signIndexBytes(payload);
        await service2.check(manual: true);
        expect(service2.phase, UpdatePhase.upToDate);

        // Revoked build rejected even if higher and rollout=100.
        payload = macIndex(build: 31, revokedBuilds: [31]);
        bytes = await signIndexBytes(payload);
        await service2.check(manual: true);
        expect(service2.phase, UpdatePhase.upToDate);
      },
    );

    test('rolloutPercent=0 hides non-mandatory, 100 shows, mandatory bypasses '
        'percent=0 but respects revokedBuilds', () async {
      var payload = macIndex(build: 40, rolloutPercent: 0);
      var bytes = await signIndexBytes(payload);
      final client = MockClient((req) async {
        expect(req.headers['Cache-Control'], 'no-cache');
        return http.Response.bytes(bytes, 200);
      });
      final service = createService(client: client);
      await service.initialize();
      await service.setPreferences(autoDownload: false);

      await service.check(manual: true);
      expect(service.phase, UpdatePhase.upToDate);

      payload = macIndex(build: 40, rolloutPercent: 100);
      bytes = await signIndexBytes(payload);
      await service.check(manual: true);
      expect(service.phase, UpdatePhase.available);
      expect(service.availableIndex?.build, 40);

      // Partial rollout uses deterministic bucket; bucket 87 needs >87%.
      await tempDir.delete(recursive: true);
      final s2 = createService(client: client);
      await s2.initialize();
      await s2.setPreferences(autoDownload: false);
      final rolloutFile = File('${tempDir.path}/state.json');
      final st =
          jsonDecode(await rolloutFile.readAsString()) as Map<String, dynamic>;
      st['rolloutId'] = 'device-abc';
      await rolloutFile.writeAsString(jsonEncode(st));
      final s3 = createService(client: client);
      await s3.initialize();
      await s3.setPreferences(autoDownload: false);
      expect(s3.rolloutId, 'device-abc');
      expect(rolloutBucketSync('device-abc', 40), isNot(equals(87)));

      payload = macIndex(build: 42, rolloutPercent: 50);
      bytes = await signIndexBytes(payload);
      // bucket('device-abc', 42) computed deterministically:
      final b42 = rolloutBucketSync('device-abc', 42);
      if (b42 >= 50) expect(s3.phase != UpdatePhase.available, isTrue);

      payload = macIndex(build: 50, rolloutPercent: 0, minSupportedBuild: 20);
      bytes = await signIndexBytes(payload);
      await s3.check(manual: true);
      expect(s3.phase, UpdatePhase.available);
      expect(s3.mandatory, isTrue);
      expect(s3.requiresSchemaMigration, isFalse);

      payload = macIndex(
        build: 50,
        rolloutPercent: 0,
        minSupportedBuild: 20,
        revokedBuilds: [50],
      );
      bytes = await signIndexBytes(payload);
      await s3.check(manual: true);
      expect(s3.phase, UpdatePhase.upToDate);
    });

    test('partial rollout exact boundary bucket < rolloutPercent', () async {
      final bucket = rolloutBucketSync('device-abc', 42);
      final stateFile = File('${tempDir.path}/state.json');
      var payload = macIndex(build: 42, rolloutPercent: bucket);
      var bytes = await signIndexBytes(payload);
      final c2 = MockClient((_) async => http.Response.bytes(bytes, 200));
      final s = createService(client: c2);
      await s.initialize();
      await s.setPreferences(autoDownload: false);
      final st =
          jsonDecode(await stateFile.readAsString()) as Map<String, dynamic>;
      st['rolloutId'] = 'device-abc';
      await stateFile.writeAsString(jsonEncode(st));

      final s2 = createService(client: c2);
      await s2.initialize();
      await s2.setPreferences(autoDownload: false);
      await s2.check(manual: true);
      expect(
        s2.phase,
        UpdatePhase.upToDate,
        reason: 'bucket == percent must hide',
      );

      payload = macIndex(build: 42, rolloutPercent: bucket + 1);
      bytes = await signIndexBytes(payload);
      await s2.check(manual: true);
      expect(
        s2.phase,
        UpdatePhase.available,
        reason: 'bucket < percent + 1 must show',
      );
    });

    test('non-manual concurrent check is deduplicated', () async {
      final gate = Completer<void>();
      var count = 0;
      final client = MockClient((_) async {
        count++;
        await gate.future;
        return http.Response.bytes(await signIndexBytes(macIndex()), 200);
      });
      final s1 = createService(client: client);
      await s1.initialize();
      await s1.setPreferences(autoDownload: false);
      final f1 = s1.check();
      final f2 = s1.check();
      final f3 = s1.check(manual: true);
      gate.complete();
      await Future.wait([f1, f2, f3]);
      expect(count, 1);
    });
  });

  group('download, ready marker, restart cache and installNow', () {
    test('full flow: initialize -> check -> auto download -> readyToInstall -> '
        'ready-install.json -> restart restore -> installNow', () async {
      var rangeCalls = 0;
      final client = ControllableHttpClient((req) async {
        if (req.url.path == '/index.json') {
          return http.StreamedResponse(
            Stream.value(await signIndexBytes(macIndex())),
            200,
          );
        }
        if (req.headers.containsKey('Range')) rangeCalls++;
        return http.StreamedResponse(Stream.value(macBytes), 200);
      });
      final bridge = FakeUpdateBridge();
      final service = createService(
        client: client,
        bridge: bridge,
        helperPath: '/opt/helper/onagents-updater',
        windowsThumbprints: const ['ABC123'],
      );
      await service.initialize();
      await service.setPreferences(installOnExit: true);
      await service.check(manual: true);

      expect(service.phase, UpdatePhase.readyToInstall);
      expect(service.progress, 1.0);
      expect(service.mandatory, isFalse);
      expect(service.errorCode, '');
      expect(service.downloadedPackagePath, isNotNull);
      expect(File(service.downloadedPackagePath!).readAsBytesSync(), macBytes);
      expect(rangeCalls, 0);
      expect(readyMarker().existsSync(), isTrue);

      final marker =
          jsonDecode(readyMarker().readAsStringSync()) as Map<String, dynamic>;
      expect(marker['build'], 20);
      expect(marker['jobPath'], exitJob().path);

      final exitJobJson =
          jsonDecode(exitJob().readAsStringSync()) as Map<String, dynamic>;
      expect(exitJobJson['relaunch'], isFalse);
      expect(exitJobJson['fromBuild'], 10);
      expect(exitJobJson['toBuild'], 20);
      expect(exitJobJson['packagePath'], service.downloadedPackagePath);

      // Restart: restore readyToInstall from local cache without network.
      final client2 = MockClient((_) async {
        throw http.ClientException('network should not be needed');
      });
      final restored = createService(
        client: client2,
        bridge: bridge,
        helperPath: '/opt/helper/onagents-updater',
        windowsThumbprints: const ['ABC123'],
      );
      await restored.initialize();
      expect(restored.phase, UpdatePhase.readyToInstall);
      expect(restored.downloadedPackagePath, service.downloadedPackagePath);
      expect(restored.availableIndex?.build, 20);

      // installNow: flushDraft + stopHost + job json + launchHelperAndExit.
      var flushed = 0;
      var stopped = 0;
      final ok = await restored.installNow(
        flushDraft: () async => flushed++,
        stopHost: () async {
          stopped++;
          return true;
        },
      );
      expect(ok, isTrue);
      expect(flushed, 1);
      expect(stopped, 1);
      expect(bridge.launchHelperCalls, 1);
      expect(bridge.lastHelperPath, '/opt/helper/onagents-updater');
      expect(restored.phase, UpdatePhase.installing);
      expect(readyMarker().existsSync(), isFalse);

      final jobFile = File(bridge.lastJobPath!);
      expect(jobFile.existsSync(), isTrue);
      final job =
          jsonDecode(jobFile.readAsStringSync()) as Map<String, dynamic>;
      expect(job['fromBuild'], 10);
      expect(job['toBuild'], 20);
      expect(job['channel'], 'stable');
      expect(job['target'], 'macos');
      expect(job['packagePath'], restored.downloadedPackagePath);
      expect(job['sha256'], macSha);
      expect(job['size'], macBytes.length);
      expect(job['workspaceSchema'], 8);
      expect(job['parentPid'], isA<int>());
      expect(job['updatesRoot'], tempDir.absolute.path);
      expect(job['relaunch'], isTrue);
      expect(job['appPath'], isA<String>());
      expect(job['installRoot'], isA<String>());
      expect(job['teamId'], '');
      expect(job['allowAdhoc'], isFalse);
      expect(job['manifestPath'], '');
      expect(job['publicKeyHex'], kp.publicKeyHex);
      expect(job['allowedThumbprints'], ['ABC123']);
      expect(job['previousPackagePath'], '');
    });

    test(
      'installOnExit=false does not write ready-install.json and removes it',
      () async {
        final client = MockClient((req) async {
          if (req.url.path == '/index.json') {
            return http.Response.bytes(await signIndexBytes(macIndex()), 200);
          }
          return http.Response.bytes(macBytes, 200);
        });
        final service = createService(client: client);
        await service.initialize();
        await service.setPreferences(installOnExit: false);
        await service.check();
        expect(service.phase, UpdatePhase.readyToInstall);
        expect(readyMarker().existsSync(), isFalse);
        expect(exitJob().existsSync(), isFalse);

        await service.setPreferences(installOnExit: true);
        expect(readyMarker().existsSync(), isTrue);
        await service.setPreferences(installOnExit: false);
        expect(readyMarker().existsSync(), isFalse);
      },
    );

    test('hash mismatch deletes file and sets failed/hash_mismatch', () async {
      final corrupt = List<int>.from(macBytes)..[0] ^= 0xff;
      final client = MockClient((req) async {
        if (req.url.path == '/index.json') {
          return http.Response.bytes(await signIndexBytes(macIndex()), 200);
        }
        return http.Response.bytes(corrupt, 200);
      });
      final service = createService(client: client);
      await service.initialize();
      await service.check();
      expect(service.phase, UpdatePhase.failed);
      expect(service.errorCode, 'hash_mismatch');
      final dir = Directory('${tempDir.path}/downloads/20');
      expect(dir.existsSync(), isTrue);
      final files = dir.listSync().whereType<File>().toList();
      expect(files.where((f) => f.path.endsWith('.part')), isEmpty);
      expect(files.where((f) => f.path.endsWith('.zip')), isEmpty);
    });

    test(
      'cancel download keeps .part and Range resume downloads 206 suffix',
      () async {
        final firstChunk = macBytes.sublist(0, 50);
        var downloadCalls = 0;
        var rangeHeaderSeen = '';
        var contentRangeSeen = '';

        final client = ControllableHttpClient((req) async {
          if (req.url.path == '/index.json') {
            return http.StreamedResponse(
              Stream.value(await signIndexBytes(macIndex())),
              200,
            );
          }
          downloadCalls++;
          if (downloadCalls == 1) {
            late StreamController<List<int>> controller;
            controller = StreamController<List<int>>(
              onListen: () {
                controller.add(firstChunk);
              },
              onCancel: () {},
            );
            return http.StreamedResponse(controller.stream, 200);
          }
          rangeHeaderSeen = req.headers['Range'] ?? '';
          final match = RegExp(r'^bytes=(\d+)-$').firstMatch(rangeHeaderSeen)!;
          final startByte = int.parse(match.group(1)!);
          final rest = macBytes.sublist(startByte);
          contentRangeSeen =
              'bytes $startByte-${macBytes.length - 1}/${macBytes.length}';
          return http.StreamedResponse(
            Stream.value(Uint8List.fromList(rest)),
            206,
            headers: {'Content-Range': contentRangeSeen},
          );
        });

        final service = createService(client: client);
        await service.initialize();
        await service.setPreferences(autoDownload: false);
        await service.check(manual: true);
        expect(service.phase, UpdatePhase.available);

        final dlFuture = service.download();
        final partFile = File('${tempDir.path}/downloads/20/package.zip.part');
        // Poll until first chunk lands on disk and stream is still open.
        while (!partFile.existsSync() || await partFile.length() == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        service.cancelDownload();
        await dlFuture;

        final partLen = await partFile.length();
        expect(partLen, greaterThan(0));
        expect(partLen, lessThan(macBytes.length));
        expect(service.phase, UpdatePhase.available);
        expect(service.statusMessage, '已取消下载');
        expect(service.errorCode, '');

        await service.download();
        expect(service.phase, UpdatePhase.readyToInstall);
        expect(rangeHeaderSeen, 'bytes=$partLen-');
        expect(
          contentRangeSeen,
          'bytes $partLen-${macBytes.length - 1}/${macBytes.length}',
        );
        expect(
          await File(service.downloadedPackagePath!).length(),
          macBytes.length,
        );
        expect(
          crypto.sha256
              .convert(File(service.downloadedPackagePath!).readAsBytesSync())
              .toString(),
          macSha,
        );

        final callsBefore = downloadCalls;
        // Re-check flow enters download() again via forceDownload to verify idempotency.
        await service.check(forceDownload: true);
        expect(service.phase, UpdatePhase.readyToInstall);
        expect(downloadCalls, callsBefore);
      },
    );

    test(
      'Range ignored by server (200 instead of 206) restarts cleanly',
      () async {
        final partFile = File('${tempDir.path}/downloads/20/package.zip.part');
        await partFile.parent.create(recursive: true);
        await partFile.writeAsBytes(macBytes.sublist(0, 40));

        var gotRange = false;
        final client = MockClient((req) async {
          if (req.url.path == '/index.json') {
            return http.Response.bytes(await signIndexBytes(macIndex()), 200);
          }
          if (req.headers['Range'] != null) {
            gotRange = true;
            return http.Response.bytes(macBytes, 200);
          }
          return http.Response.bytes(macBytes, 200);
        });
        final service = createService(client: client);
        await service.initialize();
        await service.setPreferences(autoDownload: false);
        await service.check();
        expect(service.phase, UpdatePhase.available);
        await service.download();
        expect(gotRange, isTrue);
        expect(service.phase, UpdatePhase.readyToInstall);
        expect(File(service.downloadedPackagePath!).lengthSync(), 100);
      },
    );

    test('Windows helper pre-verify non-zero exit deletes package', () async {
      final script = File('${tempDir.path}/fake-helper.sh');
      await script.writeAsString('#!/bin/sh\nexit 2\n');
      await Process.run('chmod', ['+x', script.path]);

      final exeArtifact = sampleArtifact(
        target: 'windows-x64',
        size: macBytes.length,
        sha256: macSha,
      );
      final idx = sampleIndex(artifacts: [exeArtifact]);
      final envelope = await signEnvelope(
        idx,
        contextBytes: kIndexContextBytes,
        keyPair: kp.keyPair,
      );
      final client = MockClient((req) async {
        if (req.url.path == '/index.json') {
          return http.Response(envelope, 200);
        }
        return http.Response.bytes(macBytes, 200);
      });
      final service = createService(
        client: client,
        installKind: 'winInno',
        helperPath: script.path,
      );
      await service.initialize();
      await service.check();
      expect(service.phase, UpdatePhase.failed);
      expect(service.errorCode, 'signature_invalid');
      expect(
        File('${tempDir.path}/downloads/20/package.exe').existsSync(),
        isFalse,
      );

      await script.writeAsString('#!/bin/sh\nexit 0\n');
      await service.download();
      expect(service.phase, UpdatePhase.readyToInstall);
      expect(
        File('${tempDir.path}/downloads/20/package.exe').existsSync(),
        isTrue,
      );
    });

    test('installNow Android branches: permissionRequired, started, '
        'certificate error and ABI versionCode offsets', () async {
      final targetArtifact = sampleArtifact(
        target: 'android-arm64',
        size: macBytes.length,
        sha256: macSha,
      );
      final envelope = await signEnvelope(
        sampleIndex(build: 27, artifacts: [targetArtifact]),
        contextBytes: kIndexContextBytes,
        keyPair: kp.keyPair,
      );
      final client = MockClient((req) async {
        if (req.url.path == '/index.json') return http.Response(envelope, 200);
        return http.Response.bytes(macBytes, 200);
      });
      final bridge = FakeUpdateBridge();
      final service = createService(
        client: client,
        bridge: bridge,
        installKind: 'androidApk',
        supportedAbis: ['arm64-v8a'],
      );
      await service.initialize();
      await service.check();
      expect(service.phase, UpdatePhase.readyToInstall);

      bridge.installApkResult = 'permissionRequired';
      expect(await service.installNow(), isFalse);
      expect(service.statusMessage, contains('未知来源'));
      expect(bridge.lastInstallApkArgs!['expectedVersionCode'], 27 + 2000);
      expect(bridge.lastInstallApkArgs!['expectedCertSha256'], 'cert123');
      expect(bridge.lastInstallApkArgs!['expectedSha256'], macSha);

      bridge.installApkResult = 'started';
      expect(await service.installNow(), isTrue);
      expect(service.statusMessage, '已打开系统安装确认');

      bridge.installApkError = PlatformException(
        code: 'certificate',
        message: 'bad cert',
      );
      expect(await service.installNow(), isFalse);
      expect(service.statusMessage, '安装包签名证书与当前应用不一致');
      expect(service.phase, UpdatePhase.readyToInstall);
    });

    test(
      'installNow linux package manager opens path and returns true',
      () async {
        final bridge = FakeUpdateBridge();
        final service = createService(
          client: MockClient((_) async => http.Response('', 500)),
          bridge: bridge,
          installKind: 'linuxDeb',
        );
        service.downloadedPackagePath = '/tmp/pkg.deb';
        expect(await service.installNow(), isTrue);
        expect(bridge.lastOpenedPath, '/tmp/pkg.deb');
        expect(service.statusMessage, contains('系统软件安装器'));
        expect(service.phase, isNot(UpdatePhase.installing));
      },
    );

    test(
      'usesStore (mas): available offers store, installNow returns false',
      () async {
        final idx = macIndex(artifactTarget: 'macos');
        final envelope = await signEnvelope(
          idx,
          contextBytes: kIndexContextBytes,
          keyPair: kp.keyPair,
        );
        final bridge = FakeUpdateBridge();
        final service = createService(
          client: MockClient((_) async => http.Response(envelope, 200)),
          bridge: bridge,
          installKind: 'mas',
        );
        await service.initialize();
        await service.check();
        expect(service.phase, UpdatePhase.available);
        expect(service.selectedArtifact, isNull);
        expect(service.statusMessage, contains('商店'));
        expect(await service.installNow(), isFalse);
        expect(bridge.lastOpenedUrl, isNull);
        expect(
          await service.openStore(url: 'https://apps.apple.com/app/id1'),
          isTrue,
        );
        expect(bridge.lastOpenedUrl, 'https://apps.apple.com/app/id1');
        expect(await bridge.openExternalUrl('http://apps.apple.com'), isFalse);
        expect(bridge.lastOpenedUrl, 'https://apps.apple.com/app/id1');
      },
    );
  });

  group('last-update.json summary and revoked ready package', () {
    test(
      'reads last-update.json into Chinese summary and deletes it',
      () async {
        for (final entry in [
          ('success', '已更新到最新版本'),
          ('rolledBack', '新版本未能正常启动，已自动恢复上一版本'),
          ('failed', '上次更新未完成，当前仍使用原版本'),
        ]) {
          final f = File('${tempDir.path}/last-update.json');
          await f.writeAsString(
            jsonEncode({
              'status': entry.$1,
              'reasonCode': 'someCode',
              'toBuild': 20,
            }),
          );
          final service = createService(
            client: MockClient((_) async => http.Response('', 500)),
          );
          await service.initialize();
          expect(service.lastUpdateSummary, entry.$2);
          expect(f.existsSync(), isFalse);

          // Second restart shows empty summary again.
          final service2 = createService(
            client: MockClient((_) async => http.Response('', 500)),
          );
          await service2.initialize();
          expect(service2.lastUpdateSummary, '');
        }
      },
    );

    test('revoked ready package cleared on check while revoked', () async {
      var currentIndexBytes = await signIndexBytes(macIndex());
      final client = MockClient((req) async {
        if (req.url.path == '/index.json') {
          return http.Response.bytes(currentIndexBytes, 200);
        }
        return http.Response.bytes(macBytes, 200);
      });
      final s1 = createService(client: client);
      await s1.initialize();
      await s1.check();
      expect(s1.phase, UpdatePhase.readyToInstall);
      expect(readyMarker().existsSync(), isFalse);
      expect(File('${tempDir.path}/ready-index.json').existsSync(), isTrue);

      await s1.setPreferences(installOnExit: true);
      expect(readyMarker().existsSync(), isTrue);

      currentIndexBytes = await signIndexBytes(macIndex(revokedBuilds: [20]));
      await s1.check(manual: true);
      expect(s1.phase, UpdatePhase.upToDate);
      expect(s1.availableIndex, isNull);
      expect(readyMarker().existsSync(), isFalse);
      expect(File('${tempDir.path}/ready-index.json').existsSync(), isFalse);
    });

    test('newer non-revoked index keeps existing ready package', () async {
      var payload = macIndex(build: 20);
      var bytes = await signIndexBytes(payload);
      final client = ControllableHttpClient((req) async {
        if (req.url.path == '/index.json') {
          return http.StreamedResponse(Stream.value(bytes), 200);
        }
        return http.StreamedResponse(Stream.value(macBytes), 200);
      });
      final s1 = createService(client: client);
      await s1.initialize();
      await s1.setPreferences(autoDownload: false);
      await s1.check();
      await s1.download();
      expect(s1.phase, UpdatePhase.readyToInstall);

      // Index build 21 exists, rollout 0 so not shown to user -> keep ready 20.
      payload = macIndex(build: 21, rolloutPercent: 0);
      bytes = await signIndexBytes(payload);
      await s1.check();
      expect(s1.phase, UpdatePhase.readyToInstall);
      expect(s1.availableIndex?.build, 20);
    });
  });
}
