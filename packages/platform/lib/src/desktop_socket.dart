import 'dart:convert';
import 'dart:io';

/// Keep in sync with socket_paths in apps/host/src/desktop/mod.rs. The Unix
/// socket path limit counts bytes, including the final NUL, not characters.
enum DesktopSocket {
  host,
  sync;

  String get path =>
      resolve(Platform.environment['HOME'], mac: Platform.isMacOS);

  String resolve(String? home, {required bool mac}) {
    if (home == null || !home.startsWith('/')) return '';
    final base = home.replaceFirst(RegExp(r'/+$'), '');
    final limit = mac ? 103 : 107;
    final standard = '$base/.local/share/onagents/$name.sock';
    if (utf8.encode(standard).length <= limit) return standard;
    final short = '$base/.onagents/$name';
    return utf8.encode(short).length <= limit ? short : '';
  }
}
