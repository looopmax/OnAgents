import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart' hide Action;
import 'package:lucide_icons/lucide_icons.dart';

export 'art.dart';
export 'landscape.dart';

const ink = Color(0xff1b2926);
const body = Color(0xff33423e);
const subtle = Color(0xff61716b);
const muted = Color(0xff687872);
const line = Color(0xffe5e9e5);
const surface = Color(0xfff5f7f3);
const paper = Color(0xfffcfcf9);
const sidebar = Color(0xff163a33);
const navText = Color(0xffe5f2eb);
const navSecondary = Color(0xffa6c4b8);
const gold = Color(0xffffbc67);
const accent = Color(0xff17614c);
const forest = Color(0xff124f40);
const tint = Color(0xffe4f1e8);
const teal = Color(0xff1a805f);
const amber = Color(0xffa04c0e);
const danger = Color(0xffb63a39);
// Prefer the bundled web font and its system counterpart on Linux.
String? get _primaryFont =>
    kIsWeb || defaultTargetPlatform == TargetPlatform.linux
    ? 'Noto Sans CJK SC'
    : null;

// Material buttons consume their own TextStyle, bypassing the TextTheme.
const _fallback = [
  'PingFang SC',
  'Microsoft YaHei',
  'Noto Sans CJK SC',
  'Noto Sans SC',
  'sans-serif',
];

TextStyle type(
  double size, {
  Color color = ink,
  FontWeight weight = FontWeight.w400,
  double height = 1.45,
}) => TextStyle(
  fontFamily: _primaryFont,
  fontFamilyFallback: _fallback,
  fontSize: size,
  fontWeight: weight,
  color: color,
  height: height,
);

ThemeData buildTheme({bool dark = false}) {
  final foreground = dark ? const Color(0xffe6eee9) : ink;
  final secondaryText = dark ? const Color(0xffb5c4bd) : subtle;
  final background = dark ? const Color(0xff101815) : Colors.white;
  final panel = dark ? const Color(0xff18221e) : Colors.white;
  final outline = dark ? const Color(0xff3b4a43) : line;
  final primary = dark ? const Color(0xff70c19c) : accent;
  final primaryText = dark ? const Color(0xff10251b) : Colors.white;
  final base = ThemeData(
    useMaterial3: true,
    brightness: dark ? Brightness.dark : Brightness.light,
    colorScheme: ColorScheme.fromSeed(
      seedColor: primary,
      brightness: dark ? Brightness.dark : Brightness.light,
      primary: primary,
      secondary: dark ? const Color(0xff83c9a9) : forest,
      secondaryContainer: dark ? const Color(0xff23392e) : tint,
      onSecondaryContainer: dark ? const Color(0xffd0eadb) : forest,
      surfaceTint: Colors.transparent,
      outline: dark ? const Color(0xff65776d) : const Color(0xffc8d4cd),
      outlineVariant: outline,
      onPrimary: primaryText,
      surface: panel,
      onSurface: foreground,
    ),
    fontFamily: _primaryFont,
    fontFamilyFallback: _fallback,
    scaffoldBackgroundColor: background,
    dividerColor: outline,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
  return base.copyWith(
    visualDensity: VisualDensity.standard,
    splashFactory: InkRipple.splashFactory,
    textSelectionTheme: const TextSelectionThemeData(
      selectionColor: Color(0x403c8e67),
      cursorColor: accent,
      selectionHandleColor: accent,
    ),
    chipTheme: base.chipTheme.copyWith(
      side: BorderSide(color: outline),
      selectedColor: dark ? const Color(0xff23392e) : tint,
      shape: const StadiumBorder(),
      labelStyle: type(13, weight: FontWeight.w600),
    ),
    textTheme: base.textTheme.apply(
      bodyColor: foreground,
      displayColor: foreground,
    ),
    dividerTheme: DividerThemeData(color: outline, space: 1, thickness: 1),
    iconTheme: IconThemeData(size: 20, color: secondaryText),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: secondaryText,
        shape: shape,
        minimumSize: const Size(36, 36),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      hintStyle: type(14, color: secondaryText),
      labelStyle: type(14, color: secondaryText),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(11)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(11),
        borderSide: BorderSide(color: outline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(11),
        borderSide: BorderSide(color: primary, width: 1.6),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: panel,
      surfaceTintColor: Colors.transparent,
      shape: shape,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: shape,
        backgroundColor: primary,
        foregroundColor: primaryText,
        textStyle: type(14, weight: FontWeight.w600),
        minimumSize: const Size(60, 42),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: shape,
        foregroundColor: body,
        side: const BorderSide(color: Color(0xffd9e1db)),
        textStyle: type(14, weight: FontWeight.w500),
        minimumSize: const Size(60, 42),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: shape,
        foregroundColor: forest,
        textStyle: type(14, weight: FontWeight.w600),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: shape,
      backgroundColor: dark ? const Color(0xffdce9e0) : ink,
    ),
  );
}

class Label extends StatelessWidget {
  const Label(
    this.text, {
    super.key,
    this.fg = forest,
    this.bg = tint,
    this.dot = false,
  });
  final String text;
  final Color fg, bg;
  final bool dot;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[Dot(fg), const SizedBox(width: 6)],
          Text(
            text,
            style: type(12, color: fg, weight: FontWeight.w500),
          ),
        ],
      ),
    ),
  );
}

class Dot extends StatelessWidget {
  const Dot(this.color, {super.key, this.size = 6});
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class GroupIcon extends StatelessWidget {
  const GroupIcon(this.id, {super.key, this.size = 34});
  final String id;
  final double size;
  @override
  Widget build(BuildContext context) {
    final (glyph, fg, bg) = switch (id) {
      'weekly' => (
        LucideIcons.fileText,
        const Color(0xff215c45),
        const Color(0xffc3e6cf),
      ),
      'ideas' => (
        LucideIcons.lightbulb,
        const Color(0xff784617),
        const Color(0xffffd596),
      ),
      'reading' => (
        LucideIcons.bookOpen,
        const Color(0xff3b536c),
        const Color(0xffc7e0f8),
      ),
      _ => (
        LucideIcons.messagesSquare,
        const Color(0xff803d2b),
        const Color(0xffffcbbb),
      ),
    };
    return Container(
      height: size,
      width: size,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(size * .3),
      ),
      child: Icon(glyph, color: fg, size: size * .6),
    );
  }
}
