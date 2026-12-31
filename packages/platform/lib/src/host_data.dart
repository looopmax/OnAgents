import 'dart:io';

/// Mirrors the desktop Host's data_dir. Resolving the path never creates,
/// opens or exports any files in it.
String? resolveHostDataDir({String? override}) {
  if (override != null) return override;
  final home = Platform.environment['HOME'];
  final xdg = Platform.environment['XDG_DATA_HOME'];
  if (xdg != null && xdg.startsWith('/')) return '$xdg/onagents';
  if (home != null && home.startsWith('/')) {
    return '$home/.local/share/onagents';
  }
  return null;
}
