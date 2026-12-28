import 'package:flutter/material.dart';

import '../design.dart';

enum DeviceShape { desktop, laptop, tablet, phone }

DeviceShape shapeFor(String platform) => switch (platform) {
  'Android' || 'iOS' || 'HarmonyOS' => DeviceShape.phone,
  'Windows' || 'macOS' => DeviceShape.laptop,
  _ => DeviceShape.desktop,
};

/// The same landscape is visible through each physical frame.
class DeviceArt extends StatelessWidget {
  const DeviceArt(this.shape, {super.key, this.size = 70, this.dim = false});
  final DeviceShape shape;
  final double size;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final (w, h, y, corners) = switch (shape) {
      DeviceShape.desktop => (86.0, 56.0, 4.0, 6.0),
      DeviceShape.laptop => (78.0, 52.0, 9.0, 5.0),
      DeviceShape.tablet => (49.0, 65.0, 3.5, 7.0),
      DeviceShape.phone => (34.0, 66.0, 3.0, 8.0),
    };
    final frame = dim ? const Color(0xff7e8c87) : sidebar;
    Widget bar(double width, double top, double height, Color color) =>
        Positioned(
          left: (100 - width) / 2,
          top: top,
          width: width,
          height: height,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2.5),
            ),
          ),
        );
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size * .72,
        child: FittedBox(
          child: SizedBox(
            width: 100,
            height: 72,
            child: Stack(
              children: [
                if (shape == DeviceShape.desktop) ...[
                  bar(10, 56, 12, frame),
                  bar(33, 66, 3.5, frame),
                ],
                Positioned(
                  left: (100 - w) / 2,
                  top: y,
                  width: w,
                  height: h,
                  child: Container(
                    padding: const EdgeInsets.all(3.3),
                    decoration: BoxDecoration(
                      color: frame,
                      borderRadius: BorderRadius.circular(corners),
                    ),
                    child: dim
                        ? DecoratedBox(
                            decoration: BoxDecoration(
                              color: const Color(0xffdee4e0),
                              borderRadius: BorderRadius.circular(corners - 3),
                            ),
                          )
                        : Landscape(height: h - 6.6, radius: corners - 3),
                  ),
                ),
                if (shape == DeviceShape.laptop) ...[
                  bar(94, 60, 4.6, frame),
                  bar(17, 60, 1.6, const Color(0xffbcd5c3)),
                ],
                if (shape == DeviceShape.phone) bar(10, 7, 2.5, frame),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
