import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:onagents_platform/onagents_platform.dart';

import 'update_test_helpers.dart';

void main() {
  late Directory tempDir;
  late ({SimpleKeyPair keyPair, String publicKeyHex}) kp;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('onagents_hotcfg_test');
    kp = await generateKeyPair();
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  Future<String> signHot(Map<String, dynamic> payload) => signEnvelope(
    payload,
    contextBytes: kHotConfigContextBytes,
    keyPair: kp.keyPair,
  );

  UpdateService makeService({
    required MockClient client,
    String? hotUrl = 'https://cfg.example.com/hot.json',
  }) {
    return UpdateService(
      nativeInfo: NativeUpdateInfo(
        version: '1.0.0',
        build: 10,
        installKind: UpdateInstallKind.macDirect,
      ),
      publicKeyHex: kp.publicKeyHex,
      channel: 'stable',
      indexUri: Uri.parse('https://updates.example.com/index.json'),
      hotConfigUri: hotUrl == null ? null : Uri.parse(hotUrl),
      updatesRoot: tempDir,
      httpClient: client,
      clock: () => kFixedNow,
    );
  }

  test(
    'refreshHotConfig enforces anti-replay, build range, expiry and revoke',
    () async {
      var currentEnvelope = await signHot(
        sampleHotConfig(
          configVersion: 2,
          features: {'betaFeature': true, 'retiredFeature': true},
          announcement: 'v2',
        ),
      );
      final client = MockClient((request) async {
        if (request.url.path == '/hot.json') {
          return http.Response(
            currentEnvelope,
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('not found', 404);
      });
      final service = makeService(client: client);
      await service.initialize();
      expect(service.hotConfig, isNull);

      await service.refreshHotConfig();
      expect(service.hotConfig?.configVersion, 2);
      expect(service.flag('betaFeature'), isTrue);
      expect(service.announcement, 'v2');
      expect(await File('${tempDir.path}/hot_config.json').exists(), isTrue);
      final state =
          jsonDecode(await File('${tempDir.path}/state.json').readAsString())
              as Map<String, dynamic>;
      expect(state['hotConfigVersion'], 2);

      // Equal version replay rejected.
      currentEnvelope = await signHot(
        sampleHotConfig(
          configVersion: 2,
          features: {'betaFeature': false},
          announcement: 'v2-replay',
        ),
      );
      await service.refreshHotConfig();
      expect(service.hotConfig?.announcement, 'v2');
      expect(service.flag('betaFeature'), isTrue);

      // Older version rejected.
      currentEnvelope = await signHot(
        sampleHotConfig(
          configVersion: 1,
          features: {'betaFeature': false},
          announcement: 'v1-old',
        ),
      );
      await service.refreshHotConfig();
      expect(service.hotConfig?.configVersion, 2);

      // minAppBuild too high rejected.
      currentEnvelope = await signHot(
        sampleHotConfig(
          configVersion: 3,
          minAppBuild: 11,
          announcement: 'too-high-min',
        ),
      );
      await service.refreshHotConfig();
      expect(service.hotConfig?.configVersion, 2);

      // maxAppBuild lower than current build rejected.
      currentEnvelope = await signHot(
        sampleHotConfig(
          configVersion: 3,
          maxAppBuild: 9,
          announcement: 'too-low-max',
        ),
      );
      await service.refreshHotConfig();
      expect(service.hotConfig?.configVersion, 2);

      // Expired new config rejected while last-known-good kept.
      currentEnvelope = await signHot(
        sampleHotConfig(
          configVersion: 3,
          issued: kFixedNowSec - 100000,
          expires: kFixedNowSec - 10,
          announcement: 'expired',
        ),
      );
      await service.refreshHotConfig();
      expect(service.hotConfig?.configVersion, 2);
      expect(service.announcement, 'v2');

      // Higher configVersion turning a feature off (revocation) takes effect.
      currentEnvelope = await signHot(
        sampleHotConfig(
          configVersion: 3,
          features: {'betaFeature': false},
          announcement: 'v3',
        ),
      );
      await service.refreshHotConfig();
      expect(service.hotConfig?.configVersion, 3);
      expect(service.flag('betaFeature'), isFalse);
      expect(service.hotConfig!.flag('betaFeature', true), isFalse);
      expect(service.flag('removedFlag'), isFalse);
      expect(service.flag('removedFlag', true), isTrue);
    },
  );

  test('cached last-known-good loads across restart, works when expired, '
      'and ignores corrupt cache', () async {
    var hotEnvelope = await signHot(
      sampleHotConfig(
        configVersion: 5,
        features: {'cachedFlag': true},
        issued: kFixedNowSec - 3600,
        expires: kFixedNowSec + 3600,
      ),
    );
    final client = MockClient((request) async {
      return http.Response(hotEnvelope, 200);
    });
    final service = makeService(client: client);
    await service.initialize();
    await service.refreshHotConfig();
    expect(service.flag('cachedFlag'), isTrue);

    // Restart with null hotConfigUri (local cache only) and valid time.
    final s2LocalOnly = UpdateService(
      nativeInfo: service.nativeInfo,
      publicKeyHex: kp.publicKeyHex,
      channel: 'stable',
      indexUri: Uri.parse('https://updates.example.com/index.json'),
      updatesRoot: tempDir,
      httpClient: client,
      clock: () => kFixedNow,
    );
    await s2LocalOnly.initialize();
    expect(s2LocalOnly.hotConfig?.configVersion, 5);
    expect(s2LocalOnly.flag('cachedFlag'), isTrue);
    expect(s2LocalOnly.isHotConfigExpired, isFalse);

    // Advance clock beyond expires: cached flags still loaded, marked expired.
    final s3 = UpdateService(
      nativeInfo: service.nativeInfo,
      publicKeyHex: kp.publicKeyHex,
      channel: 'stable',
      indexUri: Uri.parse('https://updates.example.com/index.json'),
      updatesRoot: tempDir,
      httpClient: client,
      clock: () => kFixedNow.add(const Duration(hours: 2)),
    );
    await s3.initialize();
    expect(s3.hotConfig?.configVersion, 5);
    expect(s3.flag('cachedFlag'), isTrue);
    expect(s3.isHotConfigExpired, isTrue);

    // hotConfigEnabled=false ignores cache.
    await s3.setPreferences(hotConfigEnabled: false);
    final s4 = makeService(client: client);
    await s4.initialize();
    expect(s4.hotConfig, isNull);
    await s4.setPreferences(hotConfigEnabled: true);

    // Corrupt cache safely ignored.
    await File('${tempDir.path}/hot_config.json').writeAsString('{broken');
    final s5 = makeService(client: client);
    await s5.initialize();
    expect(s5.hotConfig, isNull);

    // Tampered (valid JSON, wrong signature) cache ignored.
    hotEnvelope = await signHot(sampleHotConfig(configVersion: 5));
    await File('${tempDir.path}/hot_config.json').writeAsString(hotEnvelope);
    final decoded = jsonDecode(hotEnvelope) as Map<String, dynamic>;
    decoded['signature'] = '0' * 128;
    await File(
      '${tempDir.path}/hot_config.json',
    ).writeAsString(jsonEncode(decoded));
    final s6 = makeService(client: client);
    await s6.initialize();
    expect(s6.hotConfig, isNull);
  });

  test(
    'check() also fetches hotConfig tolerantly without blocking update',
    () async {
      final indexEnvelope = await signEnvelope(
        sampleIndex(build: 20),
        contextBytes: kIndexContextBytes,
        keyPair: kp.keyPair,
      );
      final client = MockClient((request) async {
        if (request.url.path == '/hot.json') return http.Response('bad', 500);
        return http.Response(indexEnvelope, 200);
      });
      final service = UpdateService(
        nativeInfo: NativeUpdateInfo(
          version: '1.0.0',
          build: 10,
          installKind: UpdateInstallKind.mas,
        ),
        publicKeyHex: kp.publicKeyHex,
        channel: 'stable',
        indexUri: Uri.parse('https://updates.example.com/index.json'),
        hotConfigUri: Uri.parse('https://updates.example.com/hot.json'),
        updatesRoot: tempDir,
        httpClient: client,
        clock: () => kFixedNow,
      )..autoDownload = false;
      await service.initialize();
      await service.check(manual: true);
      expect(service.phase, UpdatePhase.available);
      expect(service.hotConfig, isNull);
    },
  );
}
