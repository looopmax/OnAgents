import 'dart:io';

import '../application_data.dart';

import 'native_bridge.dart';
import 'update_service.dart';

const String _kDefaultStableIndexUrl =
    'https://github.com/looopmax/OnAgents/releases/latest/download/update-index.json';

/// Directory shared with native ready-install hooks (`ready-install.json`).
Future<String?> defaultUpdatesRootPath() async {
  if (Platform.isIOS) return null;
  final root = await applicationDataPath();
  return root == null ? null : '$root${Platform.pathSeparator}updates';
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
