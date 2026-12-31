import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;

const int kCurrentWorkspaceSchema = 8;
const String kUpdateChannelName = 'dev.looopmax.onagents/update.v1';

final List<int> kIndexContextBytes = [
  ...utf8.encode('OnAgents/Update/index/v1'),
  0,
];
final List<int> kHotConfigContextBytes = [
  ...utf8.encode('OnAgents/Update/hotcfg/v1'),
  0,
];

const Set<String> kUpdateTargets = {
  'macos',
  'windows-x64',
  'linux-x64-tar',
  'linux-x64-deb',
  'linux-x64-rpm',
  'linux-x64-flatpak',
  'android-arm64',
  'android-armv7',
  'android-x64',
};

final RegExp _hex64 = RegExp(r'^[0-9a-f]{64}$');
final RegExp _versionRe = RegExp(r'^\d+\.\d+\.\d+$');
final RegExp _signatureHexRe = RegExp(r'^[0-9a-f]{128}$');

bool isSha256Hex(String value) => _hex64.hasMatch(value);
bool isVersionString(String value) => _versionRe.hasMatch(value);
bool isSignatureHex(String value) => _signatureHexRe.hasMatch(value);

bool isValidHttpsUrl(String value) {
  if (!value.startsWith('https://')) return false;
  final uri = Uri.tryParse(value);
  if (uri == null || uri.scheme != 'https') return false;
  return uri.host.isNotEmpty;
}

bool isTimeWindowValid(int issued, int expires, DateTime now) {
  final utcNow = now.toUtc();
  final issuedAt = DateTime.fromMillisecondsSinceEpoch(
    issued * 1000,
    isUtc: true,
  );
  final expiresAt = DateTime.fromMillisecondsSinceEpoch(
    expires * 1000,
    isUtc: true,
  );
  return utcNow.isBefore(expiresAt) &&
      !issuedAt.isAfter(utcNow.add(const Duration(minutes: 5)));
}

String packageExtensionForTarget(String target) {
  switch (target) {
    case 'macos':
      return '.zip';
    case 'windows-x64':
      return '.exe';
    case 'linux-x64-tar':
      return '.tar.gz';
    case 'linux-x64-deb':
      return '.deb';
    case 'linux-x64-rpm':
      return '.rpm';
    case 'linux-x64-flatpak':
      return '.flatpak';
    case 'android-arm64':
    case 'android-armv7':
    case 'android-x64':
      return '.apk';
    default:
      throw FormatException('Unknown update target: $target');
  }
}

int rolloutBucketFromDigest(List<int> digestBytes) {
  if (digestBytes.length < 8) {
    throw ArgumentError.value(digestBytes, 'digestBytes', 'Needs 8 bytes');
  }
  var value = BigInt.zero;
  for (var i = 0; i < 8; i++) {
    value = (value << 8) | BigInt.from(digestBytes[i] & 0xff);
  }
  return (value % BigInt.from(100)).toInt();
}

Future<int> computeRolloutBucket(String rolloutId, int build) async {
  final digest = crypto.sha256.convert(utf8.encode('$rolloutId:$build'));
  return rolloutBucketFromDigest(digest.bytes);
}

int rolloutBucketSync(String rolloutId, int build) {
  final digest = crypto.sha256.convert(utf8.encode('$rolloutId:$build'));
  return rolloutBucketFromDigest(digest.bytes);
}

int androidVersionCode(int baseBuild, String target) {
  switch (target) {
    case 'android-armv7':
    case 'armeabi-v7a':
      return baseBuild + 1000;
    case 'android-arm64':
    case 'arm64-v8a':
      return baseBuild + 2000;
    case 'android-x64':
    case 'x86_64':
      return baseBuild + 4000;
    default:
      return baseBuild;
  }
}
