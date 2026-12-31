import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_platform/src/update/update.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('androidVersionCode', () {
    test('ABI offsets', () {
      expect(androidVersionCode(27, 'android-arm64'), 2027);
      expect(androidVersionCode(27, 'android-armv7'), 1027);
      expect(androidVersionCode(27, 'android-x64'), 4027);
      expect(androidVersionCode(27, 'arm64-v8a'), 2027);
      expect(androidVersionCode(27, 'armeabi-v7a'), 1027);
      expect(androidVersionCode(27, 'x86_64'), 4027);
    });
  });

  group('NativeUpdateInfo and target selection', () {
    test('installKind fromName and fromMap cover all values', () {
      const names = [
        'macDirect',
        'mas',
        'winInno',
        'winPortable',
        'linuxTar',
        'linuxDeb',
        'linuxRpm',
        'linuxFlatpak',
        'androidApk',
        'iosAppStore',
        'other',
      ];
      for (final n in names) {
        expect(UpdateInstallKind.fromName(n).name, n);
      }
      expect(UpdateInstallKind.fromName('bogus'), UpdateInstallKind.other);
      expect(UpdateInstallKind.fromName(null), UpdateInstallKind.other);

      final info = NativeUpdateInfo.fromMap({
        'version': '1.0.0',
        'build': 12,
        'installKind': 'winInno',
        'supportedAbis': ['x86_64'],
        'certificateSha256': 'abc',
      });
      expect(info.installKind, UpdateInstallKind.winInno);
      expect(info.supportedAbis, ['x86_64']);
      expect(info.certificateSha256, 'abc');
    });

    test('selectArtifactTarget mappings and supportedAbis order', () {
      NativeUpdateInfo info(
        UpdateInstallKind kind, {
        List<String> abis = const [],
      }) => NativeUpdateInfo(
        version: '1.0.0',
        build: 1,
        installKind: kind,
        supportedAbis: abis,
      );

      expect(info(UpdateInstallKind.macDirect).installKind.name, 'macDirect');
      expect(selectArtifactTarget(info(UpdateInstallKind.macDirect)), 'macos');
      expect(
        selectArtifactTarget(info(UpdateInstallKind.winInno)),
        'windows-x64',
      );
      expect(
        selectArtifactTarget(info(UpdateInstallKind.linuxTar)),
        'linux-x64-tar',
      );
      expect(
        selectArtifactTarget(info(UpdateInstallKind.linuxDeb)),
        'linux-x64-deb',
      );
      expect(
        selectArtifactTarget(info(UpdateInstallKind.linuxRpm)),
        'linux-x64-rpm',
      );
      expect(
        selectArtifactTarget(info(UpdateInstallKind.linuxFlatpak)),
        'linux-x64-flatpak',
      );

      expect(
        selectArtifactTarget(
          info(
            UpdateInstallKind.androidApk,
            abis: ['arm64-v8a', 'armeabi-v7a'],
          ),
        ),
        'android-arm64',
      );
      expect(
        selectArtifactTarget(
          info(
            UpdateInstallKind.androidApk,
            abis: ['armeabi-v7a', 'arm64-v8a'],
          ),
        ),
        'android-armv7',
      );
      expect(
        selectArtifactTarget(
          info(UpdateInstallKind.androidApk, abis: ['x86_64', 'arm64-v8a']),
        ),
        'android-x64',
      );
      expect(
        selectArtifactTarget(
          info(UpdateInstallKind.androidApk, abis: ['riscv64', 'x86_64']),
        ),
        'android-x64',
      );
      expect(
        selectArtifactTarget(info(UpdateInstallKind.androidApk, abis: ['x86'])),
        '',
      );
      expect(selectArtifactTarget(info(UpdateInstallKind.androidApk)), '');

      for (final k in [
        UpdateInstallKind.mas,
        UpdateInstallKind.iosAppStore,
        UpdateInstallKind.winPortable,
        UpdateInstallKind.other,
      ]) {
        expect(selectArtifactTarget(info(k)), '');
      }
    });

    test('capabilities matrix', () {
      NativeUpdateInfo info(UpdateInstallKind kind) =>
          NativeUpdateInfo(version: '1.0.0', build: 1, installKind: kind);

      for (final k in UpdateInstallKind.values) {
        final info = NativeUpdateInfo(
          version: '1.0.0',
          build: 1,
          installKind: k,
        );
        final expectHelper =
            k == UpdateInstallKind.macDirect ||
            k == UpdateInstallKind.winInno ||
            k == UpdateInstallKind.linuxTar;
        expect(info.usesDesktopHelper, expectHelper, reason: k.name);
        expect(info.canSelfInstall, expectHelper, reason: k.name);

        final noBg =
            k == UpdateInstallKind.mas ||
            k == UpdateInstallKind.iosAppStore ||
            k == UpdateInstallKind.winPortable ||
            k == UpdateInstallKind.other;
        expect(info.canBackgroundDownload, !noBg, reason: k.name);
        expect(
          info.usesStore,
          k == UpdateInstallKind.mas || k == UpdateInstallKind.iosAppStore,
          reason: k.name,
        );
      }
      expect(info(UpdateInstallKind.androidApk).canBackgroundDownload, isTrue);
      expect(info(UpdateInstallKind.linuxDeb).canBackgroundDownload, isTrue);
      expect(info(UpdateInstallKind.mas).canBackgroundDownload, isFalse);
    });
  });

  group('Rollout bucket', () {
    test('deterministic known SHA-256 vectors', () {
      // SHA-256("device-abc:42") first 8 bytes = 4c10eafdf3797cc3 -> 87
      expect(rolloutBucketSync('device-abc', 42), 87);
      expect(computeRolloutBucket('device-abc', 42), completion(87));
      // Leading high bit set: 0xa5fe8cc4ecaee0fe -> unsigned mod 100 = 58
      expect(
        rolloutBucketFromDigest([
          0xa5,
          0xfe,
          0x8c,
          0xc4,
          0xec,
          0xae,
          0xe0,
          0xfe,
        ]),
        58,
      );
      expect(rolloutBucketSync('device-1', 42), 58);
      for (var i = 0; i < 50; i++) {
        final b = rolloutBucketSync('r\$i', i + 1);
        expect(b, inInclusiveRange(0, 99));
        expect(rolloutBucketSync('r\$i', i + 1), b);
      }
    });
  });

  group('UpdateBridge method channel contract', () {
    const channel = MethodChannel(kUpdateChannelName);
    late List<MethodCall> calls;
    UpdateBridge? bridge;

    setUp(() {
      calls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            switch (call.method) {
              case 'info':
                return {
                  'version': '1.0.0',
                  'build': 5,
                  'installKind': 'androidApk',
                  'supportedAbis': ['arm64-v8a'],
                  'certificateSha256': null,
                };
              case 'openExternalUrl':
                return true;
              case 'openPath':
                return true;
              case 'installApk':
                return 'started';
              default:
                return null;
            }
          });
      bridge = UpdateBridge();
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('openExternalUrl validates https before native call', () async {
      expect(await bridge!.openExternalUrl('http://example.com'), isFalse);
      expect(await bridge!.openExternalUrl('https://'), isFalse);
      expect(await bridge!.openExternalUrl('https:///path'), isFalse);
      expect(calls, isEmpty);

      expect(
        await bridge!.openExternalUrl('https://example.com/release'),
        isTrue,
      );
      expect(calls.single.method, 'openExternalUrl');
      expect(calls.single.arguments, 'https://example.com/release');
    });

    test(
      'native info, openPath, installApk, launchHelperAndExit payloads',
      () async {
        final info = await bridge!.info();
        expect(info.installKind, UpdateInstallKind.androidApk);
        expect(info.build, 5);

        expect(await bridge!.openPath('/tmp/pkg.deb'), isTrue);
        expect(calls.last.method, 'openPath');
        expect(calls.last.arguments, '/tmp/pkg.deb');

        final r = await bridge!.installApk(
          path: '/tmp/a.apk',
          expectedSha256: 'a' * 64,
          expectedCertSha256: null,
          expectedVersionCode: 2027,
        );
        expect(r, 'started');
        expect(calls.last.method, 'installApk');
        expect(calls.last.arguments, {
          'path': '/tmp/a.apk',
          'expectedSha256': 'a' * 64,
          'expectedCertSha256': null,
          'expectedVersionCode': 2027,
        });

        await bridge!.launchHelperAndExit(helperPath: '/h', jobPath: '/j');
        expect(calls.last.method, 'launchHelperAndExit');
        expect(calls.last.arguments, {'helperPath': '/h', 'jobPath': '/j'});
      },
    );
  });
}
