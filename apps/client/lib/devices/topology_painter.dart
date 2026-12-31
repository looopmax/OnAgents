import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:onagents_ui/onagents_ui.dart' as ui;

import 'topology_model.dart';

class TopologyPaintEdge {
  const TopologyPaintEdge({
    required this.view,
    required this.from,
    required this.to,
    required this.bend,
    this.selected = false,
    this.dimmed = false,
  });

  final TopologyEdgeView view;
  final Offset from, to;
  final double bend;
  final bool selected, dimmed;
}

class TopologyPalette {
  const TopologyPalette({
    required this.probe,
    required this.link,
    required this.passive,
    required this.warning,
    required this.muted,
    required this.busy,
    required this.grid,
  });

  factory TopologyPalette.of(BuildContext context) => TopologyPalette(
    probe: ui.teal,
    link: ui.forest,
    passive: ui.subtle,
    warning: ui.amber,
    muted: ui.muted,
    busy: ui.accent,
    grid: Theme.of(context).dividerColor.withAlpha(110),
  );

  final Color probe, link, passive, warning, muted, busy, grid;

  Color forTone(TopologyEdgeTone tone) => switch (tone) {
    TopologyEdgeTone.probeOk => probe,
    TopologyEdgeTone.linkOk => link,
    TopologyEdgeTone.heartbeatOk => passive,
    TopologyEdgeTone.warning => warning,
    TopologyEdgeTone.muted => muted,
    TopologyEdgeTone.busy => busy,
  };
}

Path topologyCurvePath(Offset from, Offset to, double controlOffset) {
  final chord = to - from;
  final length = chord.distance;
  final normal = length == 0
      ? Offset.zero
      : Offset(-chord.dy / length, chord.dx / length);
  final middle = Offset((from.dx + to.dx) / 2, (from.dy + to.dy) / 2);
  final control = middle + normal * controlOffset;
  return Path()
    ..moveTo(from.dx, from.dy)
    ..quadraticBezierTo(control.dx, control.dy, to.dx, to.dy);
}

List<double>? topologyDashPattern(TopologyLineStyle style) => switch (style) {
  TopologyLineStyle.solid => null,
  TopologyLineStyle.dashed => const [7, 5],
  TopologyLineStyle.dotted => const [2.5, 5],
  TopologyLineStyle.dashDot => const [9, 4, 2, 4],
};

void paintTopologyLine(
  Canvas canvas,
  Path path,
  Paint paint,
  TopologyLineStyle style,
) {
  final pattern = topologyDashPattern(style);
  if (pattern == null) {
    canvas.drawPath(path, paint);
    return;
  }
  for (final metric in path.computeMetrics()) {
    var distance = 0.0;
    var index = 0;
    while (distance < metric.length) {
      final segment = pattern[index % pattern.length];
      if (index.isEven) {
        canvas.drawPath(
          metric.extractPath(
            distance,
            math.min(distance + segment, metric.length),
          ),
          paint,
        );
      }
      distance += segment;
      index++;
    }
  }
}

class TopologyEdgesPainter extends CustomPainter {
  const TopologyEdgesPainter({
    required this.edges,
    required this.palette,
    required this.nodeWidth,
    required this.nodeHeight,
  });

  final List<TopologyPaintEdge> edges;
  final TopologyPalette palette;
  final double nodeWidth, nodeHeight;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = palette.grid
      ..style = PaintingStyle.fill;
    for (var y = 12.0; y < size.height; y += 24) {
      for (var x = 12.0; x < size.width; x += 24) {
        canvas.drawCircle(Offset(x, y), 1, gridPaint);
      }
    }

    final ordered = List<TopologyPaintEdge>.of(edges)
      ..sort((a, b) {
        int rank(TopologyPaintEdge e) => e.selected ? 2 : (e.dimmed ? 0 : 1);
        return rank(a).compareTo(rank(b));
      });

    for (final edge in ordered) {
      final base = palette.forTone(edge.view.tone);
      final color = edge.dimmed ? base.withAlpha(125) : base;
      final width = edge.selected
          ? 2.8
          : edge.view.tone == TopologyEdgeTone.linkOk
          ? 2.2
          : 1.7;
      if (edge.selected) {
        canvas.drawPath(
          topologyCurvePath(edge.from, edge.to, edge.bend),
          Paint()
            ..color = color.withAlpha(34)
            ..style = PaintingStyle.stroke
            ..strokeWidth = width + 7
            ..strokeCap = StrokeCap.round,
        );
      }
      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      paintTopologyLine(
        canvas,
        topologyCurvePath(edge.from, edge.to, edge.bend),
        paint,
        edge.view.lineStyle,
      );
      if (edge.view.kind != TopologyEdgeKind.direct) {
        _drawArrow(canvas, edge, color, width);
      }
    }
  }

  void _drawArrow(
    Canvas canvas,
    TopologyPaintEdge edge,
    Color color,
    double strokeWidth,
  ) {
    var tipT = 0.5;
    for (var i = 96; i >= 8; i--) {
      final t = i / 100;
      final p = topologyCurvePoint(edge.from, edge.to, edge.bend, t);
      final insideTarget =
          (p.dx - edge.to.dx).abs() < nodeWidth / 2 + 6 &&
          (p.dy - edge.to.dy).abs() < nodeHeight / 2 + 6;
      if (!insideTarget) {
        tipT = t;
        break;
      }
    }
    final tip = topologyCurvePoint(edge.from, edge.to, edge.bend, tipT);
    final tangent = topologyCurveTangent(edge.from, edge.to, edge.bend, tipT);
    if (tangent.distance == 0) return;
    final direction = tangent / tangent.distance;
    final normal = Offset(-direction.dy, direction.dx);
    final length = edge.selected ? 10.0 : 8.0;
    final halfBase = edge.selected ? 5.2 : 4.2;
    final base = tip - direction * length;
    final path = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(base.dx + normal.dx * halfBase, base.dy + normal.dy * halfBase)
      ..lineTo(base.dx - normal.dx * halfBase, base.dy - normal.dy * halfBase)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant TopologyEdgesPainter oldDelegate) =>
      oldDelegate.edges != edges ||
      oldDelegate.palette != palette ||
      oldDelegate.nodeWidth != nodeWidth ||
      oldDelegate.nodeHeight != nodeHeight;
}

class TopologyLineSample extends StatelessWidget {
  const TopologyLineSample({
    super.key,
    required this.style,
    required this.color,
    this.width = 2,
  });

  final TopologyLineStyle style;
  final Color color;
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 28,
    height: 10,
    child: CustomPaint(
      painter: _LineSamplePainter(style: style, color: color, width: width),
    ),
  );
}

class _LineSamplePainter extends CustomPainter {
  const _LineSamplePainter({
    required this.style,
    required this.color,
    required this.width,
  });

  final TopologyLineStyle style;
  final Color color;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    paintTopologyLine(
      canvas,
      Path()
        ..moveTo(1, size.height / 2)
        ..lineTo(size.width - 1, size.height / 2),
      Paint()
        ..color = color
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
      style,
    );
  }

  @override
  bool shouldRepaint(covariant _LineSamplePainter oldDelegate) =>
      oldDelegate.style != style ||
      oldDelegate.color != color ||
      oldDelegate.width != width;
}
