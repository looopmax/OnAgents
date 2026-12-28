import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:onagents_demo/onagents_demo.dart';

/// Artwork is drawn in local coordinates and scales with the native surface.
class Brand extends StatelessWidget {
  const Brand({super.key, this.size = 36, this.onDark = false});
  final double size;
  final bool onDark;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _Sun(onDark));
}

class _Sun extends CustomPainter {
  const _Sun(this.onDark);
  final bool onDark;
  @override
  void paint(Canvas c, Size size) {
    c.scale(size.width / 48);
    c.translate(24, 24);
    final p = Paint()
      ..color = onDark ? const Color(0xffffbc67) : const Color(0xff18614e);
    final petal = RRect.fromRectAndRadius(
      const Rect.fromLTWH(7, -4, 17, 8),
      const Radius.circular(4),
    );
    for (var i = 0; i < 7; i++) {
      c.drawRRect(petal, p);
      c.rotate(math.pi / 4);
    }
    c.drawCircle(
      const Offset(19.5, 0),
      4.5,
      p..color = const Color(0xffff805d),
    );
  }

  @override
  bool shouldRepaint(_Sun old) => old.onDark != onDark;
}

class Avatar extends StatelessWidget {
  const Avatar(this.style, {super.key, this.size = 40, this.border = false});
  final int style;
  final double size;
  final bool border;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    padding: EdgeInsets.all(border ? 2 : 0),
    decoration: border
        ? const BoxDecoration(color: Colors.white, shape: BoxShape.circle)
        : null,
    child: CustomPaint(painter: _Portrait(style)),
  );
}

class AvatarStack extends StatelessWidget {
  const AvatarStack(this.members, {super.key, this.size = 34});
  final List<Agent> members;
  final double size;
  @override
  Widget build(BuildContext context) {
    final count = math.min(3, members.length);
    return SizedBox(
      height: size,
      width: size * (1 + math.max(0, count - 1) * .7),
      child: Stack(
        children: [
          for (var i = 0; i < count; i++)
            Positioned(
              left: size * .7 * i,
              child: Avatar(members[i].style, size: size, border: true),
            ),
        ],
      ),
    );
  }
}

class _Portrait extends CustomPainter {
  const _Portrait(this.style);
  final int style;
  static const black = Color(0xff202b30),
      paper = Color(0xfffff8e8),
      coral = Color(0xffff7553);
  static const backgrounds = [
    Color(0xffffcc76),
    Color(0xffaddbc1),
    Color(0xffffc2aa),
    Color(0xffb9dbfa),
    Color(0xffe5ccff),
    Color(0xfff8d391),
  ];
  @override
  void paint(Canvas c, Size size) {
    c.scale(size.width / 64);
    const rect = Rect.fromLTWH(0, 0, 64, 64);
    final p = Paint();
    void dot(double x, double y, double r, Color color) =>
        c.drawCircle(Offset(x, y), r, p..color = color);
    void oval(double x, double y, double w, double h, Color color) =>
        c.drawOval(
          Rect.fromCenter(center: Offset(x, y), width: w, height: h),
          p..color = color,
        );
    void fill(Path path, Color color) => c.drawPath(path, p..color = color);
    void stroke(Path path, Color color, [double width = 1.8]) => c.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
    void cheeks([double y = 40]) {
      oval(18, y, 6, 3, coral);
      oval(47, y, 6, 3, coral);
    }

    void glasses(double y, Color frame) {
      for (final x in [23.0, 41.0]) {
        c.drawCircle(
          Offset(x, y),
          7.3,
          Paint()
            ..color = frame
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2,
        );
      }
      stroke(
        Path()
          ..moveTo(30, y)
          ..quadraticBezierTo(32, y - 2, 34, y),
        frame,
        2,
      );
    }

    void eyes(double y, {Color color = black}) {
      for (final x in [23.0, 41.0]) {
        oval(x, y, 3.6, 5.2, color);
      }
    }

    void smile(double y, {Color color = black}) => stroke(
      Path()
        ..moveTo(29, y)
        ..quadraticBezierTo(32, y + 3.5, 35, y),
      color,
    );
    c.clipPath(Path()..addOval(rect));
    c.drawRect(
      rect,
      p..color = style < 0 ? const Color(0xfff2dcc5) : backgrounds[style % 6],
    );
    switch (style) {
      case -1: // Owner, with round glasses and an ochre sweater.
        const skin = Color(0xffffc698), hair = Color(0xff39302d);
        oval(31, 69, 48, 36, const Color(0xffdb7043));
        oval(32, 28, 40, 41, hair);
        for (final x in [15.0, 49.0]) {
          dot(x, 35, 4, skin);
        }
        oval(32, 34, 34, 38, skin);
        fill(
          Path()
            ..moveTo(14, 31)
            ..quadraticBezierTo(9, 10, 32, 9)
            ..quadraticBezierTo(55, 8, 50, 33)
            ..quadraticBezierTo(43, 31, 41, 21)
            ..quadraticBezierTo(29, 29, 19, 26)
            ..lineTo(14, 34),
          hair,
        );
        dot(17, 19, 6, hair);
        dot(38, 13, 7, hair);
        glasses(35, hair);
        eyes(35);
        smile(44);
        stroke(
          Path()
            ..moveTo(22, 54)
            ..quadraticBezierTo(32, 64, 42, 54),
          paper,
          2.6,
        );
      case 0: // Editor · ink cat, cream eyes and a small scarf.
        oval(32, 65, 41, 28, black);
        fill(
          Path()
            ..moveTo(11, 32)
            ..lineTo(12, 13)
            ..quadraticBezierTo(13, 9, 16, 11)
            ..lineTo(26, 19)
            ..quadraticBezierTo(32, 18, 39, 19)
            ..lineTo(49, 10)
            ..quadraticBezierTo(52, 9, 52, 14)
            ..lineTo(53, 35)
            ..quadraticBezierTo(54, 53, 32, 54)
            ..quadraticBezierTo(8, 53, 11, 32),
          black,
        );
        for (final x in [23.0, 41.0]) {
          oval(x, 33, 10, 12, paper);
          oval(x + 1, 33, 4, 7, black);
        }
        fill(
          Path()
            ..moveTo(29, 39)
            ..lineTo(35, 39)
            ..lineTo(32, 42)
            ..close(),
          coral,
        );
        stroke(
          Path()
            ..moveTo(28, 43)
            ..quadraticBezierTo(30, 45, 32, 42)
            ..quadraticBezierTo(34, 45, 36, 43),
          paper,
          1.3,
        );
        for (final side in [-1, 1]) {
          for (final i in [0, 1]) {
            stroke(
              Path()
                ..moveTo(32 + side * 14, 39 + i * 3)
                ..lineTo(32 + side * 24, 37 + i * 6),
              black,
              1.3,
            );
          }
        }
        stroke(
          Path()
            ..moveTo(18, 52)
            ..quadraticBezierTo(32, 58, 46, 52),
          coral,
          5,
        );
        fill(
          Path()
            ..moveTo(38, 56)
            ..lineTo(49, 63)
            ..lineTo(48, 52)
            ..close(),
          coral,
        );
      case 1: // Researcher · a sprout and the two leaves of an open book.
        const forest = Color(0xff186048);
        stroke(
          Path()
            ..moveTo(32, 24)
            ..lineTo(32, 14),
          forest,
          2.8,
        );
        fill(
          Path()
            ..moveTo(32, 18)
            ..quadraticBezierTo(18, 19, 17, 8)
            ..quadraticBezierTo(30, 7, 32, 18)
            ..quadraticBezierTo(34, 4, 47, 6)
            ..quadraticBezierTo(45, 19, 32, 18),
          forest,
        );
        oval(32, 61, 43, 35, forest);
        oval(32, 38, 44, 38, paper);
        eyes(36);
        cheeks(43);
        smile(43);
        fill(
          Path()
            ..moveTo(32, 58)
            ..quadraticBezierTo(22, 51, 11, 53)
            ..lineTo(14, 65)
            ..lineTo(51, 65)
            ..lineTo(53, 53)
            ..quadraticBezierTo(42, 51, 32, 58),
          const Color(0xff39865e),
        );
        stroke(
          Path()
            ..moveTo(13, 52)
            ..quadraticBezierTo(24, 51, 32, 57)
            ..quadraticBezierTo(41, 51, 51, 52),
          paper,
          2,
        );
      case 2: // Reviewer · a tangerine owl in large spectacles.
        const orange = Color(0xffdd5629);
        oval(32, 58, 41, 38, orange);
        fill(
          Path()
            ..moveTo(11, 32)
            ..lineTo(9, 12)
            ..quadraticBezierTo(20, 13, 24, 19)
            ..quadraticBezierTo(31, 16, 40, 19)
            ..quadraticBezierTo(47, 13, 55, 12)
            ..lineTo(53, 35)
            ..quadraticBezierTo(53, 56, 32, 56)
            ..quadraticBezierTo(9, 54, 11, 32),
          orange,
        );
        oval(32, 49, 32, 27, paper);
        dot(23, 33, 12, paper);
        dot(41, 33, 12, paper);
        eyes(33);
        glasses(33, black);
        fill(
          Path()
            ..moveTo(28, 41)
            ..lineTo(36, 41)
            ..lineTo(32, 47)
            ..close(),
          const Color(0xffed8b25),
        );
        for (final x in [26.0, 32.0, 38.0]) {
          stroke(
            Path()
              ..moveTo(x - 1.4, 52)
              ..lineTo(x, 54)
              ..lineTo(x + 1.4, 52),
            orange,
            1.4,
          );
        }
      case 3: // Planner · a blue whale.
        const blue = Color(0xff2a6ea8);
        fill(
          Path()
            ..moveTo(7, 48)
            ..quadraticBezierTo(7, 19, 31, 20)
            ..cubicTo(51, 20, 48, 44, 55, 40)
            ..quadraticBezierTo(62, 35, 66, 37)
            ..quadraticBezierTo(58, 66, 33, 65)
            ..quadraticBezierTo(9, 62, 7, 48),
          blue,
        );
        oval(28, 55, 38, 22, paper);
        dot(20, 37, 2.5, black);
        dot(36, 37, 2.5, black);
        stroke(
          Path()
            ..moveTo(25, 14)
            ..quadraticBezierTo(23, 7, 17, 10)
            ..moveTo(30, 15)
            ..quadraticBezierTo(31, 5, 37, 8),
          blue,
          3,
        );
        stroke(
          Path()
            ..moveTo(22, 51)
            ..quadraticBezierTo(28, 55, 34, 51),
          black,
          1.8,
        );
      case 4:
        for (var i = 0; i < 8; i++) {
          final a = i * math.pi / 4;
          dot(
            32 + 16 * math.cos(a),
            33 + 16 * math.sin(a),
            10,
            const Color(0xff8558b4),
          );
        }
        dot(32, 33, 16, paper);
        eyes(32);
        smile(39);
      default:
        for (final x in [17.0, 47.0]) {
          dot(x, 21, 9, black);
          dot(x, 21, 4, coral);
        }
        oval(32, 39, 46, 44, black);
        eyes(34, color: paper);
        oval(32, 44, 20, 15, paper);
        oval(32, 41, 7, 5, black);
        smile(46);
    }
  }

  @override
  bool shouldRepaint(_Portrait old) => old.style != style;
}

class FolderArt extends StatelessWidget {
  const FolderArt({super.key});

  @override
  Widget build(BuildContext context) =>
      const CustomPaint(size: Size(36, 32), painter: _Folder());
}

class _Folder extends CustomPainter {
  const _Folder();

  @override
  void paint(Canvas c, Size s) {
    final p = Paint();
    void sheet(double x, double y, double w, double h, Color color) =>
        c.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, w, h),
            const Radius.circular(3),
          ),
          p..color = color,
        );
    const cover = Color(0xffde8633);
    sheet(1, 3, 14, 12, cover);
    sheet(1, 6, 34, 24, cover);
    sheet(4, 9, 28, 16, const Color(0xffffe2ad));
    sheet(6, 11, 24, 15, Colors.white);
    sheet(0, 14, 36, 16, const Color(0xffffc061));
  }

  @override
  bool shouldRepaint(_Folder old) => false;
}
