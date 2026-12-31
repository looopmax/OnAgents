import 'package:flutter/services.dart';

import 'update_rules.dart';

enum UpdateInstallKind {
  macDirect,
  mas,
  winInno,
  winPortable,
  linuxTar,
  linuxDeb,
  linuxRpm,
  linuxFlatpak,
  androidApk,
  iosAppStore,
  other;

  static UpdateInstallKind fromName(String? name) {
    for (final kind in UpdateInstallKind.values) {
      if (kind.name == name) return kind;
    }
    return UpdateInstallKind.other;
  }
}

class NativeUpdateInfo {
  NativeUpdateInfo({
    required this.version,
    required this.build,
    required Object installKind,
    List? supportedAbis,
    this.certificateSha256,
  }) : installKind = installKind is UpdateInstallKind
           ? installKind
           : UpdateInstallKind.fromName(installKind as String?),
       supportedAbis = supportedAbis == null
           ? const []
           : List.unmodifiable(supportedAbis.map((e) => e.toString()).toList());

  final String version;
  final int build;
  final UpdateInstallKind installKind;
  final List<String> supportedAbis;
  final String? certificateSha256;

  factory NativeUpdateInfo.fromMap(Map<dynamic, dynamic> map) {
    return NativeUpdateInfo(
      version: (map['version'] as String?) ?? '',
      build: (map['build'] as int?) ?? 0,
      installKind: UpdateInstallKind.fromName(map['installKind'] as String?),
      supportedAbis: map['supportedAbis'] as List?,
      certificateSha256: map['certificateSha256'] as String?,
    );
  }

  bool get usesDesktopHelper =>
      installKind == UpdateInstallKind.macDirect ||
      installKind == UpdateInstallKind.winInno ||
      installKind == UpdateInstallKind.linuxTar;

  bool get canSelfInstall => usesDesktopHelper;

  bool get canBackgroundDownload {
    switch (installKind) {
      case UpdateInstallKind.mas:
      case UpdateInstallKind.iosAppStore:
      case UpdateInstallKind.winPortable:
      case UpdateInstallKind.other:
        return false;
      default:
        return true;
    }
  }

  bool get usesStore =>
      installKind == UpdateInstallKind.mas ||
      installKind == UpdateInstallKind.iosAppStore;
}

String selectArtifactTarget(NativeUpdateInfo info) {
  switch (info.installKind) {
    case UpdateInstallKind.macDirect:
      return 'macos';
    case UpdateInstallKind.winInno:
      return 'windows-x64';
    case UpdateInstallKind.linuxTar:
      return 'linux-x64-tar';
    case UpdateInstallKind.linuxDeb:
      return 'linux-x64-deb';
    case UpdateInstallKind.linuxRpm:
      return 'linux-x64-rpm';
    case UpdateInstallKind.linuxFlatpak:
      return 'linux-x64-flatpak';
    case UpdateInstallKind.androidApk:
      for (final abi in info.supportedAbis) {
        switch (abi) {
          case 'arm64-v8a':
            return 'android-arm64';
          case 'armeabi-v7a':
            return 'android-armv7';
          case 'x86_64':
            return 'android-x64';
        }
      }
      return '';
    default:
      return '';
  }
}

class UpdateBridge {
  UpdateBridge({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(kUpdateChannelName);

  final MethodChannel _channel;

  Future<NativeUpdateInfo> info() async {
    final result = await _channel.invokeMethod<Map<Object?, Object?>>('info');
    if (result == null) {
      throw PlatformException(
        code: 'info_unavailable',
        message: 'Native update info returned null',
      );
    }
    return NativeUpdateInfo.fromMap(result);
  }

  Future<bool> openExternalUrl(String url) async {
    if (!isValidHttpsUrl(url)) return false;
    final result = await _channel.invokeMethod<bool>('openExternalUrl', url);
    return result ?? false;
  }

  Future<bool> openPath(String path) async {
    final result = await _channel.invokeMethod<bool>('openPath', path);
    return result ?? false;
  }

  Future<String> installApk({
    required String path,
    required String expectedSha256,
    String? expectedCertSha256,
    required int expectedVersionCode,
  }) async {
    final result = await _channel.invokeMethod<String>('installApk', {
      'path': path,
      'expectedSha256': expectedSha256,
      'expectedCertSha256': expectedCertSha256,
      'expectedVersionCode': expectedVersionCode,
    });
    return result ?? '';
  }

  Future<void> launchHelperAndExit({
    required String helperPath,
    required String jobPath,
  }) async {
    await _channel.invokeMethod<void>('launchHelperAndExit', {
      'helperPath': helperPath,
      'jobPath': jobPath,
    });
  }
}
