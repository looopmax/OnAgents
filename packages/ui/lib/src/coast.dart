import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:flutter/material.dart';

/// A full-bleed version of the coastal landscape in the workspace.
class Coast extends StatelessWidget {
  const Coast({super.key});

  @override
  Widget build(BuildContext context) => const ExcludeSemantics(
    child: RepaintBoundary(
      child: ClipRect(
        child: CustomPaint(
          painter: _Shore(),
          isComplex: true,
          size: Size.infinite,
        ),
      ),
    ),
  );
}

class _Shore extends CustomPainter {
  const _Shore();

  @override
  void paint(Canvas canvas, Size size) {
    // Keep the sun circular and the cottages on the horizon at any aspect ratio.
    final scale = math.max(size.width / 560, size.height / 700);
    canvas.translate(
      (size.width - 560 * scale) / 2,
      (size.height - 700 * scale) / 2,
    );
    canvas.scale(scale);
    const paper = Color(0xfffff5d9), sand = Color(0xfff0cd8a);
    const pine = Color(0xff193f37), water = Color(0xff71b4a8);
    final fill = Paint();
    void shape(Color color, Path path) =>
        canvas.drawPath(path, fill..color = color);
    void rect(Color color, double x, double y, double w, double h) =>
        canvas.drawRect(Rect.fromLTWH(x, y, w, h), fill..color = color);
    void bank(Color color, Path path) => shape(
      color,
      path
        ..lineTo(562, 702)
        ..lineTo(-2, 702)
        ..close(),
    );

    rect(const Color(0xfffbe8bd), -2, -2, 564, 704);
    canvas.drawCircle(
      const Offset(122, 241),
      108,
      fill..color = const Color(0xffff8758),
    );
    shape(
      const Color(0xbafff8e6),
      Path()
        ..moveTo(130, 150)
        ..quadraticBezierTo(183, 138, 236, 141)
        ..cubicTo(280, 117, 330, 104, 359, 141)
        ..lineTo(421, 150)
        ..close(),
    );
    for (final (x, y, r) in [
      (277.0, 200.0, 10.0),
      (309.0, 179.0, 7.0),
      (254.0, 186.0, 6.0),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(x - r, y)
          ..quadraticBezierTo(x - r * .2, y - 2, x, y + 5)
          ..quadraticBezierTo(x + 3, y - 3, x + r, y - 2),
        Paint()
          ..color = pine
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2.4,
      );
    }
    bank(
      const Color(0xffb0cec1),
      Path()
        ..moveTo(-2, 322)
        ..quadraticBezierTo(146, 299, 562, 364),
    );
    bank(
      const Color(0xff83b2a2),
      Path()
        ..moveTo(-2, 348)
        ..quadraticBezierTo(138, 372, 232, 319)
        ..lineTo(562, 352),
    );
    bank(
      water,
      Path()
        ..moveTo(-2, 388)
        ..lineTo(562, 356),
    );
    for (final (x, y, w) in [
      (-4.0, 394.0, 222.0),
      (31.0, 410.0, 153.0),
      (-4.0, 426.0, 117.0),
      (60.0, 464.0, 140.0),
      (-4.0, 490.0, 85.0),
      (124.0, 523.0, 135.0),
    ]) {
      shape(
        const Color(0xfff8e4b0),
        Path()
          ..moveTo(x, y)
          ..lineTo(x + w, y - 3)
          ..lineTo(x + w * .41, y + 7)
          ..close(),
      );
    }
    bank(
      const Color(0xff97ab64),
      Path()
        ..moveTo(-2, 711)
        ..lineTo(115, 408)
        ..lineTo(335, 267)
        ..lineTo(562, 250),
    );
    // Leave the lower half of the bay visible in front of the promontory.
    shape(
      water,
      Path()
        ..moveTo(-2, 506)
        ..lineTo(115, 408)
        ..lineTo(451, 446)
        ..lineTo(0, 703)
        ..close(),
    );
    void tree(double x, double y, double height) {
      shape(
        pine,
        Path()
          ..moveTo(x, y - height)
          ..quadraticBezierTo(
            x - height * .14,
            y - height * .55,
            x - height * .08,
            y,
          )
          ..lineTo(x + height * .09, y)
          ..quadraticBezierTo(
            x + height * .13,
            y - height * .75,
            x,
            y - height,
          ),
      );
    }

    tree(325, 298, 117);
    tree(367, 307, 181);
    void home(double x, double y, double w) {
      canvas.save();
      canvas.translate(x, y);
      canvas.scale(w / 120);
      rect(paper, 0, -56, 120, 57);
      rect(sand, 75, -56, 46, 57);
      shape(
        paper,
        Path()
          ..moveTo(74, -56)
          ..lineTo(98, -87)
          ..lineTo(121, -56),
      );
      for (final dx in [9.0, 33.0, 58.0, 90.0]) {
        rect(pine, dx, -45, dx == 90 ? 17 : 13, dx == 58 ? 46 : 23);
      }
      rect(pine, 91, -67, 11, 8);
      shape(
        const Color(0xffbd482e),
        Path()
          ..moveTo(-8, -55)
          ..lineTo(22, -88)
          ..lineTo(99, -88)
          ..lineTo(72, -55)
          ..close(),
      );
      shape(
        const Color(0xff903822),
        Path()
          ..moveTo(69, -56)
          ..lineTo(98, -88)
          ..lineTo(126, -56)
          ..lineTo(122, -52)
          ..lineTo(98, -80)
          ..lineTo(73, -52)
          ..close(),
      );
      canvas.restore();
    }

    home(402, 306, 159);
    home(303, 340, 132);
    shape(
      const Color(0xff416a42),
      Path()
        ..moveTo(115, 408)
        ..lineTo(356, 333)
        ..lineTo(562, 306)
        ..lineTo(562, 412)
        ..close(),
    );
    shape(
      const Color(0xff337667),
      Path()
        ..moveTo(115, 408)
        ..lineTo(562, 371)
        ..lineTo(562, 701)
        ..lineTo(-2, 701)
        ..lineTo(-2, 612)
        ..lineTo(91, 558)
        ..lineTo(450, 448)
        ..close(),
    );
    shape(
      sand,
      Path()
        ..moveTo(562, 331)
        ..quadraticBezierTo(408, 363, 451, 439)
        ..lineTo(562, 505)
        ..lineTo(562, 471)
        ..lineTo(465, 424)
        ..quadraticBezierTo(444, 376, 562, 354)
        ..close(),
    );
    bank(
      const Color(0xff21594d),
      Path()
        ..moveTo(-2, 637)
        ..lineTo(140, 588)
        ..lineTo(438, 512)
        ..lineTo(562, 405),
    );
    bank(
      const Color(0xff133e36),
      Path()
        ..moveTo(-2, 702)
        ..lineTo(180, 620)
        ..lineTo(472, 521)
        ..lineTo(562, 533),
    );
    for (final (x, y, r) in [
      (476.0, 586.0, 8.0),
      (494.0, 565.0, 4.0),
      (504.0, 598.0, 5.0),
    ]) {
      canvas.drawCircle(Offset(x, y), r, fill..color = const Color(0xffffbb58));
    }
    final random = math.Random(58);
    for (final color in [const Color(0x0c824024), const Color(0x0ffffaf2)]) {
      canvas.drawPoints(
        PointMode.points,
        List.generate(
          16500,
          (_) => Offset(random.nextDouble() * 560, random.nextDouble() * 700),
        ),
        Paint()
          ..color = color
          ..strokeWidth = 1.45,
      );
    }
  }

  @override
  bool shouldRepaint(_Shore oldDelegate) => false;
}
