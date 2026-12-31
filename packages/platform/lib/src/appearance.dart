import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

/// Device-local visual preference shared by the native Flutter entry points.
class AppAppearance extends ChangeNotifier {
  AppAppearance({ThemeMode initial = ThemeMode.system, this.storageRoot})
    : _mode = initial;

  ThemeMode _mode;
  final Directory? storageRoot;
  Future<void> _writes = Future.value();
  bool saved = true;
  ThemeMode get mode => _mode;
  bool get dark => _mode == ThemeMode.dark;

  Future<void> load({Directory? root}) async {
    await _writes;
    final file = File(
      '${(root ?? storageRoot ?? _defaultRoot()).path}/appearance.json',
    );
    try {
      final value = jsonDecode(await file.readAsString());
      final stored = value is Map ? value['themeMode'] : null;
      _mode = switch (stored) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
    } on FileSystemException {
      _mode = ThemeMode.system;
    } on FormatException {
      _mode = ThemeMode.system;
    }
  }

  Future<void> setMode(ThemeMode value, {Directory? root}) async {
    if (_mode == value && saved) return;
    _mode = value;
    notifyListeners();
    final directory = root ?? storageRoot ?? _defaultRoot();
    // Do not let quick changes race a single temporary file or a slow rename.
    _writes = _writes.then((_) async {
      Directory? scratch;
      try {
        await directory.create(recursive: true);
        scratch = await directory.createTemp('.appearance-');
        final file = File('${scratch.path}/appearance.json');
        await file.writeAsString(
          jsonEncode({'themeMode': value.name}),
          flush: true,
        );
        await file.rename('${directory.path}/appearance.json');
        if (!saved) {
          saved = true;
          notifyListeners();
        }
      } on FileSystemException {
        saved = false;
        notifyListeners();
      } finally {
        try {
          await scratch?.delete(recursive: true);
        } on FileSystemException {
          // A cleanup error does not invalidate the committed preference.
        }
      }
    });
    await _writes;
  }

  Directory _defaultRoot() {
    if (Platform.isMacOS || Platform.isIOS) {
      return Directory(
        '${Platform.environment['HOME'] ?? '.'}/Library/Application Support/OnAgents',
      );
    }
    final xdg = Platform.environment['XDG_CONFIG_HOME'];
    final home = Platform.environment['HOME'] ?? '.';
    return Directory(
      '${xdg == null || xdg.isEmpty ? '$home/.config' : xdg}/onagents',
    );
  }
}
