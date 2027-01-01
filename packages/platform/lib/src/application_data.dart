import 'dart:io';

import 'package:flutter/services.dart';

import 'update/update_rules.dart';

Future<String?> applicationDataPath() async {
  if (Platform.isAndroid) {
    try {
      final map = await const MethodChannel(
        kUpdateChannelName,
      ).invokeMethod<Map<Object?, Object?>>('info');
      final filesDir = map?['filesDir'] as String?;
      if (filesDir != null && filesDir.startsWith('/')) {
        return filesDir;
      }
    } on Object {
      return null;
    }
    return null;
  }
  if (Platform.isMacOS || Platform.isIOS) {
    final home = Platform.environment['HOME'];
    if (home == null || home.isEmpty) return null;
    return '$home/Library/Application Support/OnAgents';
  }
  if (Platform.isWindows) {
    final local = Platform.environment['LOCALAPPDATA'];
    if (local == null || local.isEmpty) return null;
    return '$local\\OnAgents';
  }
  if (Platform.isLinux) {
    final xdg = Platform.environment['XDG_DATA_HOME'];
    if (xdg != null && xdg.startsWith('/')) {
      return '$xdg/onagents';
    }
    final home = Platform.environment['HOME'];
    if (home != null && home.startsWith('/')) {
      return '$home/.local/share/onagents';
    }
  }
  return null;
}
