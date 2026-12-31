import 'dart:io';

import 'package:flutter/services.dart';

import 'update_rules.dart';
import 'native_bridge.dart';
import 'update_service.dart';

const String _kDefaultStableIndexUrl =
    'https://github.com/looopmax/OnAgents/releases/latest/download/update-index.json';

/// Directory shared with native ready-install hooks (`ready-install.json`).
Future<String?> defaultUpdatesRootPath() async {
  if (Platform.isAndroid) {
    try {
      final map = await const MethodChannel(
        kUpdateChannelName,
      ).invokeMethod<Map<Object?, Object?>>('info');
      final filesDir = map?['filesDir'] as String?;
      if (filesDir != null && filesDir.startsWith('/')) {
        return '$filesDir/updates';
      }
    } on Object {
      return null;
    }
    return null;
  }
  if (Platform.isMacOS) {
    final home = Platform.environment['HOME'];
    if (home == null || home.isEmpty) return null;
    return '$home/Library/Application Support/OnAgents/updates';
  }
  if (Platform.isWindows) {
    final local = Platform.environment['LOCALAPPDATA'];
    if (local == null || local.isEmpty) return null;
    return '$local\\OnAgents\\updates';
  }
  if (Platform.isLinux) {
    final xdg = Platform.environment['XDG_DATA_HOME'];
    if (xdg != null && xdg.startsWith('/')) {
      return '$xdg/onagents/updates';
    }
    final home = Platform.environment['HOME'];
    if (home != null && home.startsWith('/')) {
      return '$home/.local/share/onagents/updates';
    }
  }
  return null;
}

/// Builds the standard `UpdateService` from build-time defines and native info.
Future<UpdateService?> createDefaultUpdateService({
  String? indexUrl,
  String? publicKeyHex,
  String? channel,
  String? hotConfigUrl,
  UpdateBridge? bridge,
}) async {
  const envIndex = String.fromEnvironment('ONAGENTS_UPDATE_INDEX_URL');
  const envKey = String.fromEnvironment('ONAGENTS_UPDATE_PUBLIC_KEY_HEX');
  const envChannel = String.fromEnvironment(
    'ONAGENTS_UPDATE_CHANNEL',
    defaultValue: 'stable',
  );
  const envHot = String.fromEnvironment('ONAGENTS_HOT_CONFIG_URL');

  final effectiveChannel = channel ?? envChannel;
  final effectiveIndex =
      (indexUrl ?? (envIndex.isNotEmpty ? envIndex : '')).isEmpty
      ? _kDefaultStableIndexUrl
      : (indexUrl ?? envIndex);
  final effectiveKey = publicKeyHex ?? envKey;
  final effectiveHot = hotConfigUrl ?? (envHot.isEmpty ? null : envHot);

  final updatesRootPath = await defaultUpdatesRootPath();
  if (updatesRootPath == null) return null;
  final resolvedBridge = bridge ?? UpdateBridge();
  final nativeInfo = await resolvedBridge.info();
  return UpdateService(
    nativeInfo: nativeInfo,
    publicKeyHex: effectiveKey,
    channel: effectiveChannel,
    indexUri: Uri.parse(effectiveIndex),
    hotConfigUri: effectiveHot == null ? null : Uri.parse(effectiveHot),
    updatesRoot: Directory(updatesRootPath),
    bridge: resolvedBridge,
  );
}
