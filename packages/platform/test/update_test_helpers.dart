import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:onagents_platform/src/update/update.dart';

String toHex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Future<({SimpleKeyPair keyPair, String publicKeyHex})> generateKeyPair() async {
  final keyPair = await Ed25519().newKeyPair();
  final publicKey = await keyPair.extractPublicKey();
  return (keyPair: keyPair, publicKeyHex: toHex(publicKey.bytes));
}

Future<String> signEnvelope(
  Map<String, dynamic> payload, {
  required List<int> contextBytes,
  required SimpleKeyPair keyPair,
}) {
  return buildSignedEnvelope(
    payloadBytes: utf8.encode(jsonEncode(payload)),
    contextBytes: contextBytes,
    keyPair: keyPair,
  );
}

final DateTime kFixedNow = DateTime.utc(2026, 12, 31, 12, 0, 0);
final int kFixedNowSec = kFixedNow.millisecondsSinceEpoch ~/ 1000;

Map<String, dynamic> sampleArtifact({
  String target = 'macos',
  String url = 'https://updates.example.com/pkg',
  int size = 100,
  String? sha256,
  int workspaceSchema = 8,
}) {
  return {
    'target': target,
    'url': url,
    'size': size,
    'sha256': sha256 ?? 'a' * 64,
    'workspaceSchema': workspaceSchema,
  };
}

Map<String, dynamic> sampleIndex({
  int build = 20,
  String channel = 'stable',
  int minSupportedBuild = 1,
  int rolloutPercent = 100,
  int? issued,
  int? expires,
  List<int>? revokedBuilds,
  List<Map<String, dynamic>>? artifacts,
}) {
  return {
    'format': 1,
    'channel': channel,
    'build': build,
    'version': '1.2.$build',
    'minSupportedBuild': minSupportedBuild,
    'rolloutPercent': rolloutPercent,
    'issued': issued ?? (kFixedNowSec - 3600),
    'expires': expires ?? (kFixedNowSec + 86400),
    'revokedBuilds': revokedBuilds ?? <int>[],
    'artifacts': artifacts ?? [sampleArtifact()],
  };
}

Map<String, dynamic> sampleHotConfig({
  int configVersion = 1,
  int minAppBuild = 1,
  int maxAppBuild = 0,
  Map<String, Object>? features,
  String announcement = '',
  int? issued,
  int? expires,
}) {
  return {
    'format': 1,
    'configVersion': configVersion,
    'schemaVersion': 1,
    'issued': issued ?? (kFixedNowSec - 3600),
    'expires': expires ?? (kFixedNowSec + 86400),
    'minAppBuild': minAppBuild,
    'maxAppBuild': maxAppBuild,
    'features': features ?? {'newUi': true},
    'announcement': announcement,
    'modelPresets': [
      {'name': 'fast', 'model': 'demo'},
    ],
  };
}

class FakeUpdateBridge extends UpdateBridge {
  FakeUpdateBridge()
    : super(channel: const MethodChannel('test.onagents/update.fake'));

  String installApkResult = 'started';
  Object? installApkError;
  Map<String, Object?>? lastInstallApkArgs;

  String? lastOpenedPath;
  String? lastOpenedUrl;

  String? lastHelperPath;
  String? lastJobPath;
  int launchHelperCalls = 0;

  @override
  Future<bool> openExternalUrl(String url) async {
    if (!isValidHttpsUrl(url)) return false;
    lastOpenedUrl = url;
    return true;
  }

  @override
  Future<bool> openPath(String path) async {
    lastOpenedPath = path;
    return true;
  }

  @override
  Future<String> installApk({
    required String path,
    required String expectedSha256,
    String? expectedCertSha256,
    required int expectedVersionCode,
  }) async {
    lastInstallApkArgs = {
      'path': path,
      'expectedSha256': expectedSha256,
      'expectedCertSha256': expectedCertSha256,
      'expectedVersionCode': expectedVersionCode,
    };
    final err = installApkError;
    if (err != null) throw err;
    return installApkResult;
  }

  @override
  Future<void> launchHelperAndExit({
    required String helperPath,
    required String jobPath,
  }) async {
    launchHelperCalls++;
    lastHelperPath = helperPath;
    lastJobPath = jobPath;
  }
}
