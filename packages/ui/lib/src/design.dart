import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart' hide Action;
import 'package:lucide_icons_flutter/lucide_icons.dart';

export 'art.dart';
export 'landscape.dart';

/// GitHub mark glyph preserved from the original Lucide set (U+F336).
const IconData kGithubMarkIcon = IconData(
  0xf336,
  fontFamily: 'OnAgentsBrand',
  fontPackage: 'onagents_ui',
);

bool _darkDesign = false;
void setDesignDarkMode(bool value) => _darkDesign = value;

const _lightInk = Color(0xff1b2926);
const _lightBody = Color(0xff33423e);
const _lightSubtle = Color(0xff546760);
const _lightMuted = Color(0xff5d6d66);
const _lightLine = Color(0xffdfe7e2);
const _lightSurface = Color(0xfff2f6f4);
const _lightPaper = Color(0xfff9fbfa);
const _lightSidebar = Color(0xff163a33);
const _lightNavText = Color(0xffe5f2eb);
const _lightNavSecondary = Color(0xffa6c4b8);
const gold = Color(0xffffbc67);
const _lightAccent = Color(0xff17614c);
const _lightForest = Color(0xff124f40);
const _lightTint = Color(0xffe4f1e8);
const _lightTeal = Color(0xff147452);
const _lightAmber = Color(0xffa04c0e);
const _lightDanger = Color(0xffb63a39);

Color get ink => _darkDesign ? const Color(0xffe6eee9) : _lightInk;
Color get body => _darkDesign ? const Color(0xffc7d4cd) : _lightBody;
Color get subtle => _darkDesign ? const Color(0xffb0c1b8) : _lightSubtle;
Color get muted => _darkDesign ? const Color(0xffadbbb4) : _lightMuted;
Color get line => _darkDesign ? const Color(0xff3b4b42) : _lightLine;
Color get surface => _darkDesign ? const Color(0xff1b2821) : _lightSurface;
Color get paper => _darkDesign ? const Color(0xff141d18) : _lightPaper;
Color get navigationCanvas =>
    _darkDesign ? const Color(0xff15231f) : const Color(0xffedf2f0);
Color get navigationSelection =>
    _darkDesign ? const Color(0xff29483d) : const Color(0xffd1e7dd);
Color get sidebar => _darkDesign ? const Color(0xff102d23) : _lightSidebar;
Color get navText => _darkDesign ? const Color(0xffe3f1e7) : _lightNavText;
Color get navSecondary =>
    _darkDesign ? const Color(0xffabd0ba) : _lightNavSecondary;
Color get accent => _darkDesign ? const Color(0xff75cba0) : _lightAccent;
Color get forest => _darkDesign ? const Color(0xffa5d4b9) : _lightForest;
Color get tint => _darkDesign ? const Color(0xff263b2e) : _lightTint;
Color get teal => _darkDesign ? const Color(0xff83d5ae) : _lightTeal;
Color get amber => _darkDesign ? const Color(0xffffc279) : _lightAmber;
Color get danger => _darkDesign ? const Color(0xffff8b82) : _lightDanger;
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
  Color? color,
  FontWeight weight = FontWeight.w400,
  double height = 1.45,
}) => TextStyle(
  fontFamily: _primaryFont,
  fontFamilyFallback: _fallback,
  fontSize: size,
  fontWeight: weight,
  color: _adaptTextColor(color ?? _lightInk),
  height: height,
);

Color _adaptTextColor(Color color) {
  if (!_darkDesign) return color;
  if (color == _lightInk) return ink;
  if (color == _lightBody) return body;
  if (color == _lightSubtle) return subtle;
  if (color == _lightMuted) return muted;
  if (color == _lightForest) return forest;
  if (color == _lightAccent) return accent;
  if (color == _lightTeal) return teal;
  if (color == _lightAmber) return amber;
  if (color == _lightDanger) return danger;
  return color;
}

ThemeData buildTheme({bool dark = false}) {
  final foreground = dark ? const Color(0xffe6eee9) : _lightInk;
  final secondaryText = dark ? const Color(0xffb5c4bd) : _lightSubtle;
  final background = dark ? const Color(0xff101815) : Colors.white;
  final panel = dark ? const Color(0xff18221e) : Colors.white;
  final outline = dark ? const Color(0xff3b4a43) : _lightLine;
  final primary = dark ? const Color(0xff70c19c) : _lightAccent;
  final primaryText = dark ? const Color(0xff10251b) : Colors.white;
  final field = dark ? const Color(0xff202e28) : _lightPaper;
  final edge = dark ? const Color(0xff65776d) : const Color(0xffb8cac0);
  final base = ThemeData(
    useMaterial3: true,
    brightness: dark ? Brightness.dark : Brightness.light,
    colorScheme: ColorScheme.fromSeed(
      seedColor: primary,
      brightness: dark ? Brightness.dark : Brightness.light,
      primary: primary,
      secondary: dark ? const Color(0xff83c9a9) : _lightForest,
      secondaryContainer: dark ? const Color(0xff23392e) : _lightTint,
      onSecondaryContainer: dark ? const Color(0xffd0eadb) : _lightForest,
      surfaceTint: Colors.transparent,
      outline: edge,
      onSurfaceVariant: secondaryText,
      surfaceContainerLow: field,
      error: dark ? const Color(0xffff8b82) : _lightDanger,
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
    splashFactory: NoSplash.splashFactory,
    hoverColor: primary.withValues(alpha: .06),
    focusColor: primary.withValues(alpha: .14),
    highlightColor: primary.withValues(alpha: .1),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: panel,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: field,
        foregroundColor: secondaryText,
        selectedBackgroundColor: primary,
        selectedForegroundColor: primaryText,
        side: BorderSide(color: edge),
        shape: shape,
        textStyle: type(14, weight: FontWeight.w600),
      ),
    ),
    textSelectionTheme: TextSelectionThemeData(
      selectionColor: Color(0x403c8e67),
      cursorColor: primary,
      selectionHandleColor: primary,
    ),
    chipTheme: base.chipTheme.copyWith(
      side: BorderSide(color: outline),
      selectedColor: dark ? const Color(0xff23392e) : _lightTint,
      shape: const StadiumBorder(),
      labelStyle: type(13, color: foreground, weight: FontWeight.w600),
    ),
    textTheme: base.textTheme
        .apply(bodyColor: foreground, displayColor: foreground)
        .copyWith(
          titleLarge: type(
            20,
            color: foreground,
            weight: FontWeight.w700,
            height: 1.3,
          ),
          titleMedium: type(16, color: foreground, weight: FontWeight.w600),
          bodyMedium: type(14, color: foreground, height: 1.5),
          bodySmall: type(13, color: secondaryText),
          labelSmall: type(12, color: secondaryText, weight: FontWeight.w500),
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
      filled: true,
      fillColor: field,
      hintStyle: type(14, color: secondaryText),
      labelStyle: type(14, color: secondaryText),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: edge),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: primary, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
        textStyle: type(14, color: primaryText, weight: FontWeight.w600),
        minimumSize: const Size(60, 44),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: shape,
        foregroundColor: dark ? const Color(0xffc7d4cd) : _lightBody,
        side: BorderSide(color: edge),
        textStyle: type(14, weight: FontWeight.w500),
        minimumSize: const Size(60, 44),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: shape,
        foregroundColor: dark ? const Color(0xffa5d4b9) : _lightForest,
        textStyle: type(
          14,
          color: dark ? const Color(0xffa5d4b9) : _lightForest,
          weight: FontWeight.w600,
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: shape,
      backgroundColor: dark ? const Color(0xffdce9e0) : _lightInk,
    ),
  );
}

class Label extends StatelessWidget {
  Label(this.text, {super.key, Color? fg, Color? bg, this.dot = false})
    : fg = fg ?? forest,
      bg = bg ?? tint;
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
          Flexible(
            child: Text(
              text,
              style: type(12, color: fg, weight: FontWeight.w500),
            ),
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
