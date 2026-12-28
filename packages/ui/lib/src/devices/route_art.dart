import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A small landscape for the space header, in the same palette as DeviceArt.
class RouteArt extends StatelessWidget {
  const RouteArt({super.key});
  static const ratio = 360 / 144;
  @override
  Widget build(BuildContext context) => const ExcludeSemantics(
    child: RepaintBoundary(
      child: AspectRatio(
        aspectRatio: ratio,
        child: CustomPaint(painter: _Flight(), isComplex: true),
      ),
    ),
  );
}

class _Flight extends CustomPainter {
  const _Flight();
  @override
  void paint(Canvas c, Size size) {
    const deep = Color(0xff11483c),
        jade = Color(0xff378161),
        light = Color(0xffaabf79),
        sun = Color(0xffff9160),
        sky = Color(0xfff9ecd1),
        cream = Color(0xfffff8e4),
        honey = Color(0xffffc96a);
    final brush = Paint();
    void shape(Path path, Color color) =>
        c.drawPath(path, brush..color = color);
    void field(Rect rect, Color color) =>
        c.drawRect(rect, brush..color = color);
    void tree(double x, double y, double s) {
      c.save();
      c.translate(x, y);
      c.scale(s);
      field(const Rect.fromLTWH(-1, 0, 2, 11), deep);
      shape(
        Path()
          ..moveTo(0, -40)
          ..quadraticBezierTo(15, 5, 0, 4)
          ..quadraticBezierTo(-13, 6, 0, -40),
        deep,
      );
      shape(
        Path()
          ..moveTo(0, -34)
          ..quadraticBezierTo(-12, 5, -1, 2)
          ..close(),
        jade,
      );
      c.restore();
    }

    void house(double x, double y, double s) {
      c.save();
      c.translate(x, y);
      c.scale(s);
      field(const Rect.fromLTWH(0, -16, 33, 16), cream);
      field(const Rect.fromLTWH(18, -15, 15, 15), honey);
      field(const Rect.fromLTWH(2, -29, 4, 12), deep);
      shape(
        Path()
          ..moveTo(-3, -15)
          ..lineTo(9, -29)
          ..lineTo(26, -29)
          ..lineTo(37, -15)
          ..close(),
        sun,
      );
      shape(
        Path()
          ..moveTo(0, -15)
          ..lineTo(9, -26)
          ..lineTo(18, -15)
          ..close(),
        cream,
      );
      field(const Rect.fromLTWH(7, -10, 5, 10), deep);
      field(const Rect.fromLTWH(22, -10, 4, 5), deep);
      c.restore();
    }

    // A half-tone sky fades into the copy area on the left.
    final bounds = Offset.zero & size;
    c.drawRect(
      bounds,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xffeaf3e8), sky],
          end: Alignment(.5, 0),
        ).createShader(bounds),
    );
    // Taller text adds sky above the scene without stretching the artwork.
    final scale = size.width / 360;
    c.translate(0, size.height - 144 * scale);
    c.scale(scale);
    c.drawCircle(const Offset(293, 57), 32, brush..color = sun);
    for (final (x, y, w) in [
      (243.0, 51.0, 44.0),
      (282.0, 57.0, 36.0),
      (139.0, 33.0, 27.0),
    ]) {
      field(Rect.fromLTWH(x, y, w, 2.2), cream);
    }
    shape(
      Path()
        ..moveTo(16, 144)
        ..quadraticBezierTo(117, 52, 231, 88)
        ..quadraticBezierTo(296, 41, 360, 62)
        ..lineTo(360, 144)
        ..close(),
      light,
    );
    shape(
      Path()
        ..moveTo(34, 144)
        ..quadraticBezierTo(146, 65, 360, 110)
        ..lineTo(360, 144)
        ..close(),
      const Color(0xffefc55d),
    );
    shape(
      Path()
        ..moveTo(119, 144)
        ..quadraticBezierTo(273, 66, 360, 82)
        ..lineTo(360, 144)
        ..close(),
      jade,
    );
    shape(
      Path()
        ..moveTo(6, 144)
        ..quadraticBezierTo(74, 81, 259, 144)
        ..close(),
      jade,
    );
    tree(76, 101, .58);
    tree(88, 101, .7);
    house(97, 108, .9);
    tree(278, 79, .64);
    house(289, 85, .84);
    tree(330, 82, 1.08);
    tree(346, 90, .69);
    shape(
      Path()
        ..moveTo(229, 144)
        ..quadraticBezierTo(266, 119, 329, 125)
        ..lineTo(360, 108)
        ..lineTo(360, 144)
        ..close(),
      deep,
    );
    tree(304, 119, .6);
    tree(320, 126, 1.15);
    shape(
      Path()
        ..moveTo(0, 144)
        ..quadraticBezierTo(35, 105, 163, 144)
        ..close(),
      deep,
    );
    final random = math.Random(14);
    for (var i = 0; i < 1450; i++) {
      final p = Offset(random.nextDouble() * 360, random.nextDouble() * 144);
      c.drawCircle(
        p,
        .25 + random.nextDouble() * .52,
        brush
          ..color = i.isEven
              ? const Color(0x2252431b)
              : const Color(0x36ffffff),
      );
    }
    final arc = Path()
      ..moveTo(111, 73)
      ..cubicTo(136, 12, 213, 6, 256, 61)
      ..quadraticBezierTo(270, 81, 294, 53);
    final path = arc.computeMetrics().first;
    for (double s = 0; s < path.length; s += 6) {
      c.drawCircle(
        path.getTangentForOffset(s)!.position,
        1.22,
        brush..color = deep,
      );
    }
    c.translate(197, 25);
    c.rotate(.13);
    shape(
      Path()
        ..moveTo(-29, -4)
        ..lineTo(25, -15)
        ..lineTo(11, 18)
        ..lineTo(-9, 5)
        ..close(),
      deep,
    );
    shape(
      Path()
        ..moveTo(-29, -4)
        ..lineTo(25, -15)
        ..lineTo(-7, 2)
        ..close(),
      cream,
    );
    shape(
      Path()
        ..moveTo(-7, 2)
        ..lineTo(25, -15)
        ..lineTo(-2, 6)
        ..lineTo(-5, 17)
        ..close(),
      const Color(0xffd38a2c),
    );
    shape(
      Path()
        ..moveTo(-2, 6)
        ..lineTo(25, -15)
        ..lineTo(11, 18)
        ..close(),
      honey,
    );
  }

  @override
  bool shouldRepaint(_Flight old) => false;
}
