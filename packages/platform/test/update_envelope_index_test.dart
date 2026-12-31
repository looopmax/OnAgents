import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_platform/src/update/update.dart';

import 'update_test_helpers.dart';

void main() {
  late ({SimpleKeyPair keyPair, String publicKeyHex}) kp;

  setUpAll(() async {
    kp = await generateKeyPair();
  });

  Future<String> signIndex(Map<String, dynamic> payload) => signEnvelope(
    payload,
    contextBytes: kIndexContextBytes,
    keyPair: kp.keyPair,
  );

  Future<UpdateIndex> parseIndex(String envelope) => UpdateIndex.verifyAndParse(
    envelope,
    publicKeyHex: kp.publicKeyHex,
    expectedChannel: 'stable',
  );

  group('Signed envelope', () {
    test('sign and verify roundtrip preserves exact bytes', () async {
      final payload = sampleIndex();
      payload['customExtra'] = {
        'nested': [1, 2, '三'],
      };
      final envelope = await signIndex(payload);
      final index = await parseIndex(envelope);
      expect(index.build, 20);
      expect(index.channel, 'stable');
      expect(index.version, '1.2.20');
      expect(index.rawEnvelope, envelope);
      expect(index.rawPayload['customExtra'], {
        'nested': [1, 2, '三'],
      });
    });

    test('optional index defaults apply', () async {
      final envelope = await signIndex(sampleIndex());
      final index = await parseIndex(envelope);
      expect(index.notes, '');
      expect(index.notesUrl, '');
      expect(index.revokedBuilds, isEmpty);
      expect(index.artifacts.single.manifestUrl, '');
    });

    test('tampering 1 byte of payload fails verification', () async {
      final envelope = await signIndex(sampleIndex());
      final map = jsonDecode(envelope) as Map<String, dynamic>;
      final bytes = base64Decode(map['payload'] as String);
      bytes[0] = bytes[0] ^ 0x01;
      map['payload'] = base64Encode(bytes);
      await expectLater(parseIndex(jsonEncode(map)), throwsFormatException);
    });

    test('tampering signature fails verification', () async {
      final envelope = await signIndex(sampleIndex());
      final map = jsonDecode(envelope) as Map<String, dynamic>;
      final sig = map['signature'] as String;
      final last = sig[127] == '0' ? '1' : '0';
      map['signature'] = '${sig.substring(0, 127)}$last';
      await expectLater(parseIndex(jsonEncode(map)), throwsFormatException);
    });

    test(
      'context separation: hotcfg-signed envelope rejected as index',
      () async {
        final hotEnvelope = await signEnvelope(
          sampleHotConfig(),
          contextBytes: kHotConfigContextBytes,
          keyPair: kp.keyPair,
        );
        await expectLater(parseIndex(hotEnvelope), throwsFormatException);
        final cfg = await HotConfig.verifyAndParse(
          hotEnvelope,
          publicKeyHex: kp.publicKeyHex,
        );
        expect(cfg.schemaVersion, 1);
      },
    );

    test('wrong public key rejected', () async {
      final other = await generateKeyPair();
      final envelope = await signIndex(sampleIndex());
      await expectLater(
        UpdateIndex.verifyAndParse(
          envelope,
          publicKeyHex: other.publicKeyHex,
          expectedChannel: 'stable',
        ),
        throwsFormatException,
      );
    });

    test('wrong channel rejected', () async {
      final envelope = await signIndex(sampleIndex(channel: 'preview'));
      await expectLater(parseIndex(envelope), throwsFormatException);
    });

    test('invalid base64 and unpadded base64 rejected', () async {
      final badB64 = jsonEncode({
        'payload': r'not-valid-base64-$$$',
        'signature': 'a' * 128,
      });
      await expectLater(parseIndex(badB64), throwsFormatException);

      final raw = utf8.encode('{"hello":"world"}');
      final unpadded = base64Encode(raw).replaceAll('=', '');
      final envelope = await buildSignedEnvelope(
        payloadBytes: raw,
        contextBytes: kIndexContextBytes,
        keyPair: kp.keyPair,
      );
      final map = jsonDecode(envelope) as Map<String, dynamic>;
      map['payload'] = unpadded;
      await expectLater(parseIndex(jsonEncode(map)), throwsFormatException);
    });

    test('signature format and key count checks', () async {
      for (final badSig in ['A' * 128, 'a' * 127, 'g' * 128]) {
        await expectLater(
          parseIndex(jsonEncode({'payload': 'e30=', 'signature': badSig})),
          throwsFormatException,
        );
      }
      await expectLater(
        parseIndex(
          jsonEncode({'payload': 'e30=', 'signature': 'a' * 128, 'extra': 1}),
        ),
        throwsFormatException,
      );
      await expectLater(
        parseIndex(jsonEncode({'payload': 'e30='})),
        throwsFormatException,
      );
    });

    test('envelope and decoded payload size limits', () async {
      final tooBigEnvelope = jsonEncode({
        'payload': 'A' * (513 * 1024),
        'signature': 'a' * 128,
      });
      await expectLater(parseIndex(tooBigEnvelope), throwsFormatException);

      final bigPayload = sampleIndex();
      bigPayload['padding'] = 'x' * (260 * 1024);
      final envelope = await signIndex(bigPayload);
      await expectLater(parseIndex(envelope), throwsFormatException);

      final emptySigned = await buildSignedEnvelope(
        payloadBytes: const [],
        contextBytes: kIndexContextBytes,
        keyPair: kp.keyPair,
      );
      await expectLater(parseIndex(emptySigned), throwsFormatException);
    });
  });

  group('Index field validation', () {
    Future<void> expectBad(Map<String, dynamic> payload) async {
      final envelope = await signIndex(payload);
      await expectLater(parseIndex(envelope), throwsFormatException);
    }

    test('version regex', () async {
      for (final v in ['1.2', '1.2.3.4', 'v1.2.3', '1.2.3-beta', '']) {
        final p = sampleIndex()..['version'] = v;
        await expectBad(p);
      }
      final p = sampleIndex()..['version'] = '0.0.0';
      expect((await parseIndex(await signIndex(p))).version, '0.0.0');
    });

    test('build bounds', () async {
      for (final b in [0, -1, 2147483648, 1.5, '20']) {
        final p = sampleIndex()..['build'] = b;
        await expectBad(p);
      }
      final p = sampleIndex()..['build'] = 2147483647;
      expect((await parseIndex(await signIndex(p))).build, 2147483647);
    });

    test('artifact size, sha256, url, schema and manifestUrl', () async {
      for (final size in [0, -1, 536870913]) {
        final p = sampleIndex(artifacts: [sampleArtifact(size: size)]);
        await expectBad(p);
      }
      for (final sha in ['a' * 63, 'A' * 64, 'z' * 64]) {
        final p = sampleIndex(artifacts: [sampleArtifact(sha256: sha)]);
        await expectBad(p);
      }
      for (final url in [
        'http://example.com/a.zip',
        'https://',
        'https:///a',
      ]) {
        final p = sampleIndex(artifacts: [sampleArtifact(url: url)]);
        await expectBad(p);
      }
      await expectBad(
        sampleIndex(artifacts: [sampleArtifact(workspaceSchema: 0)]),
      );
      final badManifest = sampleArtifact()..['manifestUrl'] = 'http://m';
      await expectBad(sampleIndex(artifacts: [badManifest]));

      final maxSize = sampleIndex(artifacts: [sampleArtifact(size: 536870912)]);
      expect(
        (await parseIndex(await signIndex(maxSize))).artifacts.single.size,
        536870912,
      );
    });

    test('artifact target whitelist, list size and format fields', () async {
      await expectBad(
        sampleIndex(artifacts: [sampleArtifact(target: 'linux-i386')]),
      );
      final emptyList = sampleIndex(artifacts: []);
      await expectBad(emptyList);
      final tooMany = sampleIndex(
        artifacts: List.generate(33, (_) => sampleArtifact()),
      );
      await expectBad(tooMany);

      for (final entry in [
        ('format', 2),
        ('minSupportedBuild', -1),
        ('rolloutPercent', 101),
        ('rolloutPercent', -1),
        ('revokedBuilds', [0]),
        ('revokedBuilds', [-3]),
        ('revokedBuilds', ['1']),
        ('notes', '中' * 3000),
        ('notesUrl', 'http://example.com/n'),
      ]) {
        final p = sampleIndex()..[entry.$1] = entry.$2;
        await expectBad(p);
      }
    });

    test(
      'time window validation and verifyAndParse does not check expiry',
      () async {
        await expectBad(
          sampleIndex(issued: kFixedNowSec, expires: kFixedNowSec),
        );
        await expectBad(
          sampleIndex(
            issued: kFixedNowSec,
            expires: kFixedNowSec + 90 * 86400 + 1,
          ),
        );
        await expectBad(sampleIndex(issued: 0, expires: 1000));

        final exact90 = sampleIndex(
          issued: kFixedNowSec,
          expires: kFixedNowSec + 90 * 86400,
        );
        await parseIndex(await signIndex(exact90));

        final expired = sampleIndex(
          issued: kFixedNowSec - 200000,
          expires: kFixedNowSec - 100,
        );
        final parsed = await parseIndex(await signIndex(expired));
        expect(parsed.isTimeValid(kFixedNow), isFalse);
      },
    );
  });

  group('HotConfig field validation', () {
    Future<HotConfig> parseHot(Map<String, dynamic> payload) async {
      final envelope = await signEnvelope(
        payload,
        contextBytes: kHotConfigContextBytes,
        keyPair: kp.keyPair,
      );
      return HotConfig.verifyAndParse(envelope, publicKeyHex: kp.publicKeyHex);
    }

    test('defaults and flag fallback', () async {
      final p = sampleHotConfig(features: {'a.b-1': true})
        ..remove('minAppBuild');
      (p..remove('maxAppBuild'))
        ..remove('announcement')
        ..remove('modelPresets');
      final cfg = await parseHot(p);
      expect(cfg.minAppBuild, 1);
      expect(cfg.maxAppBuild, 0);
      expect(cfg.announcement, '');
      expect(cfg.modelPresets, isEmpty);
      expect(cfg.flag('a.b-1'), isTrue);
      expect(cfg.flag('missing'), isFalse);
      expect(cfg.flag('missing', true), isTrue);
      expect(cfg.flag('a.b-1', false), isTrue);
    });

    test('rejects invalid feature keys, counts and values', () async {
      for (final key in ['', '1abc', '_abc', 'a' * 65, 'a b']) {
        await expectLater(
          parseHot(sampleHotConfig(features: {key: true})),
          throwsFormatException,
        );
      }
      await expectLater(
        parseHot(sampleHotConfig(features: {'ok': 'yes'})),
        throwsFormatException,
      );
      final many = {for (var i = 0; i < 129; i++) 'k$i': true};
      await expectLater(
        parseHot(sampleHotConfig(features: many)),
        throwsFormatException,
      );
    });

    test('rejects invalid schema/config versions and limits', () async {
      await expectLater(
        parseHot(sampleHotConfig(configVersion: 0)),
        throwsFormatException,
      );
      final badSchema = sampleHotConfig()..['schemaVersion'] = 2;
      await expectLater(parseHot(badSchema), throwsFormatException);
      await expectLater(
        parseHot(sampleHotConfig(announcement: '中' * 1400)),
        throwsFormatException,
      );
      final badPresets = sampleHotConfig()
        ..['modelPresets'] = List.generate(65, (_) => {'a': 1});
      await expectLater(parseHot(badPresets), throwsFormatException);
      final nonMapPreset = sampleHotConfig()..['modelPresets'] = [42];
      await expectLater(parseHot(nonMapPreset), throwsFormatException);
      final badMin = sampleHotConfig(minAppBuild: 0);
      await expectLater(parseHot(badMin), throwsFormatException);
      final badMax = sampleHotConfig(maxAppBuild: -1);
      await expectLater(parseHot(badMax), throwsFormatException);
    });
  });
}
