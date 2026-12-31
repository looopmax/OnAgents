import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:onagents/settings/update_lifecycle.dart';
import 'package:onagents/settings/update_pane.dart';
import 'package:onagents_platform/onagents_platform.dart';

class _FakeBridge extends UpdateBridge {
  _FakeBridge(this.infoResult);
  final NativeUpdateInfo infoResult;
  String? launchedHelper;
  String? launchedJob;

  @override
  Future<NativeUpdateInfo> info() async => infoResult;

  @override
  Future<bool> openExternalUrl(String url) async => true;

  @override
  Future<String> installApk({
    required String path,
    required String expectedSha256,
    String? expectedCertSha256,
    required int expectedVersionCode,
  }) async => 'started';

  @override
  Future<void> launchHelperAndExit({
    required String helperPath,
    required String jobPath,
  }) async {
    launchedHelper = helperPath;
    launchedJob = jobPath;
  }
}

Future<(UpdateService, Directory, SimpleKeyPair)> _serviceWithIndex(
  NativeUpdateInfo nativeInfo, {
  int indexBuild = 30,
  List<String>? targets,
  String? notes,
}) async {
  final root = await Directory.systemTemp.createTemp('oa-pane-test-');
  final pair = await Ed25519().newKeyPair();
  final pubBytes = (await pair.extractPublicKey()).bytes;
  final pubHex = pubBytes
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
  final pkg = utf8.encode('release package bytes');
  final digest = (await Sha256().hash(pkg)).bytes;
  final shaHex = digest.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
  final payload = {
    'format': 1,
    'channel': 'stable',
    'build': indexBuild,
    'version': '0.6.0',
    'notes': notes ?? '修复若干问题',
    'notesUrl': '',
    'issued': now - 60,
    'expires': now + 86400,
    'minSupportedBuild': 0,
    'rolloutPercent': 100,
    'revokedBuilds': <int>[],
    'artifacts': [
      for (final t in targets ?? const ['macos'])
        {
          'target': t,
          'url': 'https://updates.example.test/pkg-$t',
          'size': pkg.length,
          'sha256': shaHex,
          'workspaceSchema': 8,
          'manifestUrl': '',
        },
    ],
  };
  final canonical = jsonEncode(payload);
  // Build with sorted keys so Python-compatible canonical json is not required
  // for Dart Ed25519 (it signs raw bytes).
  final envelope = await buildSignedEnvelope(
    payloadBytes: utf8.encode(canonical),
    contextBytes: kIndexContextBytes,
    keyPair: pair,
  );

  final client = MockClient((request) async {
    if (request.method == 'GET' &&
        request.url.path.endsWith('update-index.json')) {
      return http.Response(envelope, 200);
    }
    return http.Response.bytes(pkg, 200);
  });
  final bridge = _FakeBridge(nativeInfo);
  final service = UpdateService(
    nativeInfo: nativeInfo,
    publicKeyHex: pubHex,
    channel: 'stable',
    indexUri: Uri.parse('https://updates.example.test/update-index.json'),
    updatesRoot: root,
    bridge: bridge,
    httpClient: client,
  );
  await service.initialize();
  return (service, root, pair);
}

Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  tearDown(() {
    AppUpdates.overrideInstance = null;
  });

  testWidgets(
    'macDirect shows automatic preferences and ready install button',
    (tester) async {
      final info = NativeUpdateInfo(
        version: '0.6.0',
        build: 26,
        installKind: UpdateInstallKind.macDirect,
      );
      final tuple = (await tester.runAsync(() => _serviceWithIndex(info)))!;
      final service = tuple.$1;
      final dir = tuple.$2;
      addTearDown(() async => dir.deleteSync(recursive: true));

      await tester.runAsync(() => service.check(forceDownload: true));
      expect(service.phase, UpdatePhase.readyToInstall);

      var called = false;
      await tester.pumpWidget(
        _wrap(
          UpdatePane(
            service: service,
            onInstallNow: (s) async {
              called = true;
              return true;
            },
          ),
        ),
      );
      await tester.pump();

      expect(find.text('退出时自动安装'), findsOneWidget);
      expect(find.textContaining('已就绪'), findsOneWidget);
      final button = find.byKey(const ValueKey('update-install-now'));
      expect(button, findsOneWidget);

      await tester.ensureVisible(button);
      await tester.pump();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(called, isTrue);
    },
  );

  testWidgets('mas install kind hides download and exposes App Store button', (
    tester,
  ) async {
    final info = NativeUpdateInfo(
      version: '0.6.0',
      build: 26,
      installKind: UpdateInstallKind.mas,
    );
    final tuple = (await tester.runAsync(() => _serviceWithIndex(info)))!;
    final service = tuple.$1;
    final dir = tuple.$2;
    addTearDown(() async => dir.deleteSync(recursive: true));
    await tester.runAsync(() => service.check(manual: true));

    await tester.pumpWidget(_wrap(const UpdatePane()));
    // Replace with service-backed pane to render actual service states.
    await tester.pumpWidget(_wrap(UpdatePane(service: service)));
    await tester.pump();

    expect(find.text('退出时自动安装'), findsNothing);
    expect(find.byKey(const ValueKey('update-download')), findsNothing);
    expect(find.textContaining('Mac App Store'), findsWidgets);
  });

  testWidgets('announcement from L1 hot config renders in banner', (
    tester,
  ) async {
    final info = NativeUpdateInfo(
      version: '0.6.0',
      build: 26,
      installKind: UpdateInstallKind.linuxTar,
    );
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('oa-banner-test-'),
    ))!;
    addTearDown(() => root.deleteSync(recursive: true));
    final pair = await tester.runAsync(() => Ed25519().newKeyPair());
    final pubHex = (await pair!.extractPublicKey()).bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final envelope = (await tester.runAsync(
      () => buildSignedEnvelope(
        payloadBytes: utf8.encode(
          jsonEncode({
            'format': 1,
            'configVersion': 2,
            'schemaVersion': 1,
            'issued': now - 30,
            'expires': now + 86400,
            'minAppBuild': 1,
            'maxAppBuild': 0,
            'features': {'newEditor': true},
            'announcement': '模型服务已更新默认参数',
            'modelPresets': [],
          }),
        ),
        contextBytes: kHotConfigContextBytes,
        keyPair: pair,
      ),
    ))!;
    final client = MockClient((_) async => http.Response(envelope, 200));
    final service = UpdateService(
      nativeInfo: info,
      publicKeyHex: pubHex,
      channel: 'stable',
      indexUri: Uri.parse('https://updates.example.test/update-index.json'),
      hotConfigUri: Uri.parse('https://updates.example.test/hotcfg.json'),
      updatesRoot: root,
      bridge: _FakeBridge(info),
      httpClient: client,
    );
    await tester.runAsync(() async {
      await service.initialize();
      await service.refreshHotConfig();
    });
    expect(service.hotConfig?.flag('newEditor'), isTrue);
    expect(service.announcement, '模型服务已更新默认参数');

    await tester.pumpWidget(_wrap(UpdateBanner(service: service)));
    await tester.pump();
    expect(find.text('模型服务已更新默认参数'), findsOneWidget);
  });
}
