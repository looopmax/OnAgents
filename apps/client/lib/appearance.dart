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
  Widget build(BuildContext context) => LayoutBuilder(
    key: const ValueKey('appearance-theme-mode'),
    builder: (context, bounds) {
      final width = bounds.maxWidth.clamp(0.0, 360.0);
      final stacked =
          width < (MediaQuery.textScalerOf(context).scale(13) * 4 + 24) * 3;
      final colors = Theme.of(context).colorScheme;
      return SizedBox(
        width: width,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (mode, label) in const [
              (ThemeMode.system, '跟随系统'),
              (ThemeMode.light, '浅色'),
              (ThemeMode.dark, '深色'),
            ])
              SizedBox(
                width: stacked ? width : (width - 16) / 3,
                child: Semantics(
                  selected: value == mode,
                  button: true,
                  inMutuallyExclusiveGroup: true,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.all(8),
                      side: BorderSide(
                        color: value == mode
                            ? colors.primary
                            : colors.outlineVariant,
                        width: value == mode ? 2 : 1,
                      ),
                      backgroundColor: value == mode
                          ? colors.secondaryContainer
                          : colors.surface,
                      foregroundColor: colors.onSurface,
                    ),
                    onPressed: () => onChanged(mode),
                    child: Flex(
                      direction: stacked ? Axis.horizontal : Axis.vertical,
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        _WindowPreview(mode),
                        if (stacked)
                          Expanded(child: Text(label))
                        else
                          Text(label, style: const TextStyle(fontSize: 13)),
                        if (stacked && value == mode)
                          Icon(
                            Icons.check_circle,
                            color: colors.primary,
                            size: 18,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _WindowPreview extends StatelessWidget {
  const _WindowPreview(this.mode);
  final ThemeMode mode;

  @override
  Widget build(BuildContext context) {
    final dark = mode == ThemeMode.dark;
    final split = mode == ThemeMode.system;
    return ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: SizedBox(
        width: 52,
        height: 34,
        child: Row(
          children: [
            ColoredBox(
              color: dark ? const Color(0xff29483d) : const Color(0xffc4ded2),
              child: const SizedBox(width: 14, height: 34),
            ),
            Expanded(
              child: ColoredBox(
                color: dark || split
                    ? const Color(0xff15231f)
                    : const Color(0xffedf2f0),
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 16,
                        height: 4,
                        color: dark || split ? Colors.white70 : Colors.black45,
                      ),
                      const Spacer(),
                      Container(
                        height: 8,
                        color: dark || split
                            ? const Color(0xff75cba0)
                            : const Color(0xff17614c),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AppearanceToggle extends StatelessWidget {
  const AppearanceToggle({super.key});
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IconButton(
      tooltip: dark ? '切换浅色外观' : '切换深色外观',
      icon: Icon(
        dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
        size: 18,
      ),
      onPressed: () =>
          appAppearance.setMode(dark ? ThemeMode.light : ThemeMode.dark),
    );
  }
}
