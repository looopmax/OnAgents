import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

/// Device-local visual preference shared by the native Flutter entry points.
class AppAppearance extends ChangeNotifier {
  AppAppearance({ThemeMode initial = ThemeMode.system, this.storageRoot})
    : _mode = initial;

  ThemeMode _mode;
  Directory? storageRoot;
  ThemeMode get mode => _mode;
  bool get dark => _mode == ThemeMode.dark;

  Future<void> load({Directory? root}) async {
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
    if (_mode == value) return;
    _mode = value;
    notifyListeners();
    final directory = root ?? storageRoot ?? _defaultRoot();
    await directory.create(recursive: true);
    final file = File('${directory.path}/appearance.json');
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(jsonEncode({'themeMode': value.name}));
    await temporary.rename(file.path);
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

final appAppearance = AppAppearance();

class ThemeModeSelector extends StatelessWidget {
  const ThemeModeSelector({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final ThemeMode value;
  final ValueChanged<ThemeMode> onChanged;

  @override
  Widget build(BuildContext context) => SegmentedButton<ThemeMode>(
    key: const ValueKey('appearance-theme-mode'),
    showSelectedIcon: false,
    segments: const [
      ButtonSegment(value: ThemeMode.system, label: Text('跟随系统')),
      ButtonSegment(value: ThemeMode.light, label: Text('浅色')),
      ButtonSegment(value: ThemeMode.dark, label: Text('深色')),
    ],
    selected: {value},
    onSelectionChanged: (values) => onChanged(values.first),
  );
}
