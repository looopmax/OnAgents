import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:flutter/material.dart';

/// One panoramic illustration for the task sheet, its thumbnail and the report.
/// The sky and hills crop from the sides; the sun and studio keep their shape.
class Landscape extends StatelessWidget {
  const Landscape({super.key, this.height = 114, this.radius = 14});
  final double height, radius;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: const CustomPaint(painter: _FieldNotes(), isComplex: true),
        ),
      ),
    ),
  );
}

class _FieldNotes extends CustomPainter {
  const _FieldNotes();

  @override
  void paint(Canvas c, Size size) {
    final scale = math.max(size.width / 340, size.height / 140);
    c.translate(
      (size.width - 340 * scale) / 2,
      (size.height - 140 * scale) * .5,
    );
    c.scale(scale);
    const sky = Color(0xffffeed0),
        sun = Color(0xffff8457),
        pale = Color(0xfffff9e4);
    const ink = Color(0xff163e34),
        pine = Color(0xff246249),
        leaf = Color(0xff52936b);
    final p = Paint();
    void fill(Path path, Color color) => c.drawPath(path, p..color = color);
    void stroke(Path path, Color color, [double width = 1.1]) => c.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width,
    );
    void rect(double x, double y, double w, double h, Color color) =>
        c.drawRect(Rect.fromLTWH(x, y, w, h), p..color = color);
    void hill(Path path, Color color) => fill(
      path
        ..lineTo(341, 141)
        ..lineTo(-1, 141)
        ..close(),
      color,
    );
    final random = math.Random(301);
    rect(-1, -1, 342, 142, sky);
    c.drawCircle(const Offset(228, 44), 27, p..color = sun);
    for (final (x, y, w) in [
      (40.0, 28.0, 44.0),
      (285.0, 20.0, 34.0),
      (142.0, 45.0, 20.0),
    ]) {
      fill(
        Path()
          ..moveTo(x - w, y)
          ..quadraticBezierTo(x - w * .8, y - 5, x - w * .5, y - 3)
          ..quadraticBezierTo(x, y - w * .36, x + w * .42, y - 3)
          ..quadraticBezierTo(x + w * .72, y - 6, x + w, y)
          ..close(),
        pale,
      );
    }
    for (final (x, y, r) in [
      (104.0, 34.0, 6.0),
      (119.0, 25.0, 4.0),
      (134.0, 30.0, 3.5),
    ]) {
      stroke(
        Path()
          ..moveTo(x - r, y - r * .4)
          ..quadraticBezierTo(x - 1, y - r * .3, x, y + 2)
          ..quadraticBezierTo(x + 1, y - 2, x + r, y - r * .8),
        ink,
        1.5,
      );
    }
    hill(
      Path()
        ..moveTo(-1, 54)
        ..quadraticBezierTo(57, 42, 118, 75)
        ..cubicTo(175, 41, 174, 67, 224, 56)
        ..quadraticBezierTo(309, 36, 341, 48),
      const Color(0xffb5c5a2),
    );
    hill(
      Path()
        ..moveTo(-1, 51)
        ..cubicTo(55, 35, 110, 83, 164, 73)
        ..cubicTo(211, 60, 232, 86, 341, 44),
      const Color(0xff78a58a),
    );
    hill(
      Path()
        ..moveTo(-1, 75)
        ..quadraticBezierTo(73, 60, 138, 83)
        ..cubicTo(238, 91, 254, 47, 341, 58),
      leaf,
    );
    hill(
      Path()
        ..moveTo(-1, 91)
        ..quadraticBezierTo(140, 72, 341, 78),
      const Color(0xfff1c762),
    );
    for (var i = 0; i < 4; i++) {
      final y = 80 + i * 4.0;
      stroke(
        Path()
          ..moveTo(220, y)
          ..quadraticBezierTo(275, y - 5, 341, y + 5),
        const Color(0xffda9e40),
        1.3,
      );
    }
    void tree(double x, double y, double h, Color color) {
      final w = h * .14;
      rect(x - h * .017, y - h * .44, h * .034, h * .45, ink);
      fill(
        Path()
          ..moveTo(x, y - h)
          ..cubicTo(
            x - w * .5,
            y - h * .97,
            x - w * 1.5,
            y - h * .35,
            x - w * .65,
            y - h * .21,
          )
          ..quadraticBezierTo(x, y - h * .12, x + w * .67, y - h * .21)
          ..cubicTo(
            x + w * 1.4,
            y - h * .33,
            x + w * .3,
            y - h * .98,
            x,
            y - h,
          ),
        color,
      );
    }

    tree(261, 83, 31, pine);
    tree(269, 83, 44, ink);
    tree(278, 84, 25, pine);
    tree(102, 89, 33, pine);
    tree(111, 87, 49, ink);
    tree(121, 88, 29, pine);
    // Small field studio and a winding cream trail.
    rect(139, 68, 34, 20, const Color(0xffe4a45b));
    rect(136, 60, 4, 12, ink);
    fill(
      Path()
        ..moveTo(123, 71)
        ..lineTo(136, 57)
        ..lineTo(167, 57)
        ..lineTo(178, 71)
        ..close(),
      const Color(0xffd7522e),
    );
    fill(
      Path()
        ..moveTo(126, 70)
        ..lineTo(136, 59)
        ..lineTo(146, 70)
        ..lineTo(146, 88)
        ..lineTo(126, 88)
        ..close(),
      pale,
    );
    stroke(
      Path()
        ..moveTo(123, 71)
        ..lineTo(136, 57)
        ..lineTo(148, 71),
      ink,
      2.5,
    );
    rect(133, 77, 6, 11, ink);
    rect(134, 69, 4, 4, pine);
    for (final x in [151.0, 163.0]) {
      rect(x, 75, 5, 7, pine);
    }
    hill(
      Path()
        ..moveTo(-1, 78)
        ..cubicTo(104, 78, 171, 103, 251, 96)
        ..quadraticBezierTo(309, 92, 341, 72),
      const Color(0xff9db74d),
    );
    fill(
      Path()
        ..moveTo(134, 87)
        ..cubicTo(192, 94, 266, 97, 204, 114)
        ..cubicTo(174, 122, 166, 132, 199, 141)
        ..lineTo(142, 141)
        ..cubicTo(125, 113, 219, 110, 212, 102)
        ..quadraticBezierTo(210, 97, 132, 88)
        ..close(),
      pale,
    );
    // Foreground hedges, with small strokes of yellow wildflowers.
    fill(
      Path()
        ..moveTo(-1, 73)
        ..quadraticBezierTo(63, 75, 158, 108)
        ..quadraticBezierTo(102, 121, 135, 141)
        ..lineTo(-1, 141)
        ..close(),
      const Color(0xff467e47),
    );
    fill(
      Path()
        ..moveTo(188, 141)
        ..quadraticBezierTo(233, 105, 341, 80)
        ..lineTo(341, 141)
        ..close(),
      pine,
    );
    tree(299, 109, 50, pine);
    tree(313, 106, 78, ink);
    tree(322, 108, 55, pine);
    tree(31, 107, 78, ink);
    tree(17, 109, 47, pine);
    tree(47, 99, 53, pine);
    for (var i = 0; i < 28; i++) {
      final x = i * 5.0;
      stroke(
        Path()
          ..moveTo(x - 14, 103 + x * .18)
          ..lineTo(x + 10, 95 + x * .12),
        const Color(0xff77994d),
        .9,
      );
    }
    for (final side in [0, 1]) {
      c.save();
      if (side == 1) {
        c.translate(340, 3);
        c.scale(-1, 1);
      }
      fill(
        Path()
          ..moveTo(-1, 95)
          ..quadraticBezierTo(86, 104, 117, 141)
          ..lineTo(-1, 141)
          ..close(),
        ink,
      );
      for (var i = 0; i < 32; i++) {
        final x = random.nextDouble() * 88,
            y = 110 + random.nextDouble() * 26 + x * .14;
        stroke(
          Path()
            ..moveTo(x, y)
            ..lineTo(x + 3, y - 5),
          const Color(0xff7f9e5d),
          1.2,
        );
        if (i % 2 == 0) {
          c.drawCircle(
            Offset(x + 3, y - 5),
            1.65,
            p..color = i % 4 == 0 ? sun : const Color(0xffffcb59),
          );
        }
      }
      c.restore();
    }
    if (size.width > 140) {
      for (final color in [const Color(0x1c28190d), const Color(0x29fff5d9)]) {
        final grain = List.generate(
          3800,
          (_) => Offset(random.nextDouble() * 340, random.nextDouble() * 140),
        );
        c.drawPoints(
          PointMode.points,
          grain,
          Paint()
            ..color = color
            ..strokeWidth = .8,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_FieldNotes old) => false;
}
