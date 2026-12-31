import 'package:flutter/material.dart';
import 'package:onagents_platform/onagents_platform.dart' show AppAppearance;

export 'package:onagents_platform/onagents_platform.dart' show AppAppearance;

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
