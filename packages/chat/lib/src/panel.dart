import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// One fenced onagents-panel per completed reply. Only plain text and
/// read-only data can be constructed. Never interpret URLs or action names.
class AgentReply extends StatelessWidget {
  const AgentReply(
    this.text, {
    super.key,
    required this.style,
    this.formatText,
  });
  final String text;
  final TextStyle style;
  final TextSpan Function(String)? formatText;

  Widget _plain(String value) => formatText == null
      ? SelectableText(value, style: style)
      : SelectableText.rich(formatText!(value), style: style);

  @override
  Widget build(BuildContext context) {
    final match = RegExp(
      r'^```onagents-panel\r?\n',
      multiLine: true,
    ).firstMatch(text);
    if (match == null) return _plain(text);
    final end = RegExp(
      r'^```\r?$',
      multiLine: true,
    ).firstMatch(text.substring(match.end));
    Widget fallback() => SelectableText(text, style: style);
    if (end == null || end.start > 16384) return fallback();
    final raw = text.substring(match.end, match.end + end.start);
    // Bound nesting before decoding, even for malformed JSON.
    var depth = 0;
    var quoted = false;
    for (var i = 0; i < raw.length; i++) {
      final c = raw[i];
      if (quoted && c == '\\') {
        i++;
        continue;
      }
      if (c == '"') quoted = !quoted;
      if (quoted) continue;
      if (c == '[' || c == '{') depth++;
      if (c == ']' || c == '}') depth--;
      if (depth > 12 || depth < 0) return fallback();
    }
    try {
      final panel = _Panel().build(jsonDecode(raw), 0);
      final before = text.substring(0, match.start).trimRight();
      final after = text.substring(match.end + end.end).trimLeft();
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (before.isNotEmpty) _plain(before),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: panel,
          ),
          if (after.isNotEmpty) _plain(after),
        ],
      );
    } on FormatException {
      return fallback();
    }
  }
}

void _check(bool valid) {
  if (!valid) throw const FormatException('Invalid panel');
}

String _label(Object? value, [int limit = 96]) {
  _check(
    value is String &&
        value.trim().isNotEmpty &&
        value.length <= limit &&
        !RegExp(
          r'[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]',
        ).hasMatch(value),
  );
  return (value as String).trim();
}

List _items(Object? value, int limit) {
  _check(value is List && value.isNotEmpty && value.length <= limit);
  return value as List;
}

class _Panel {
  int nodes = 0;
  int cells = 0;

  Widget build(Object? data, int depth) {
    if (data is! Map<String, dynamic> || depth > 3 || ++nodes > 12) {
      throw const FormatException();
    }
    final kind = data['type'];
    void keys(Set<String> allowed) => _check(
      data.keys.every((key) => key == 'type' || allowed.contains(key)),
    );
    if (kind == 'column' || kind == 'grid') {
      keys({'children'});
      final children = [
        for (final child in _items(data['children'], 6))
          build(child, depth + 1),
      ];
      if (kind == 'column') {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: children,
        );
      }
      return LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth >= 572
              ? (box.maxWidth - 12) / 2
              : box.maxWidth;
          return Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final child in children)
                SizedBox(width: width, child: child),
            ],
          );
        },
      );
    }
    final title = _label(data['title'], 80);
    if (kind == 'note') {
      keys({'title', 'text'});
      return _Card(title: title, child: Text(_label(data['text'], 512)));
    }
    final source = _label(data['source'], 160);
    if (kind == 'table') {
      keys({'title', 'source', 'columns', 'rows'});
      final columns = _items(
        data['columns'],
        8,
      ).map((v) => _label(v, 48)).toList();
      _check(columns.toSet().length == columns.length);
      final rows = _items(data['rows'], 100);
      cells += columns.length * rows.length;
      _check(cells <= 800);
      final values = <List<String>>[];
      for (final row in rows) {
        _check(row is List && row.length == columns.length);
        values.add([
          for (final v in row as List)
            v is num && v.isFinite ? _number(v) : _label(v, 160),
        ]);
      }
      return _Card(title: title, source: source, child: _Rows(columns, values));
    }
    _check(kind == 'trend' || kind == 'compare');
    keys({'title', 'source', 'unit', 'labels', 'values'});
    final unit = _label(data['unit'], 24);
    final labels = _items(
      data['labels'],
      32,
    ).map((v) => _label(v, 40)).toList();
    final values = _items(data['values'], 32);
    _check(
      labels.length == values.length &&
          labels.length >= 2 &&
          labels.toSet().length == labels.length &&
          values.every((v) => v is num && v.isFinite && v.abs() <= 1e12),
    );
    final numbers = values.cast<num>();
    return _Card(
      title: title,
      source: source,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${kind == "trend" ? "趋势" : "对比"} · 单位 $unit'),
          _Plot(labels, numbers, kind == 'trend'),
          Material(
            type: MaterialType.transparency,
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('查看数据表'),
              children: [
                _Rows(
                  ['项目', '数值（$unit）'],
                  [
                    for (var i = 0; i < labels.length; i++)
                      [labels[i], _number(numbers[i])],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _number(num value) =>
    value is double && value == value.truncateToDouble() && value.abs() <= 1e12
    ? value.toInt().toString()
    : value.toString();

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child, this.source});
  final String title;
  final String? source;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colorScheme.outlineVariant),
        color: theme.colorScheme.surface,
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(title, style: theme.textTheme.titleMedium),
            ),
            Text(
              source == null ? '成员说明' : '成员标注来源 · $source',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _Rows extends StatefulWidget {
  const _Rows(this.columns, this.rows);
  final List<String> columns;
  final List<List<String>> rows;
  @override
  State<_Rows> createState() => _RowsState();
}

class _RowsState extends State<_Rows> {
  int shown = 6;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final row in widget.rows.take(shown))
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: LayoutBuilder(
                builder: (context, box) {
                  final count =
                      (box.maxWidth /
                              (130 *
                                  MediaQuery.textScalerOf(context).scale(14) /
                                  14))
                          .floor()
                          .clamp(1, row.length);
                  return Wrap(
                    runSpacing: 6,
                    children: [
                      for (var i = 0; i < row.length; i++)
                        SizedBox(
                          width: box.maxWidth / count,
                          child: Semantics(
                            label: '${widget.columns[i]}，${row[i]}',
                            excludeSemantics: true,
                            child: Padding(
                              padding: const EdgeInsetsDirectional.only(end: 8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.columns[i],
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  Text(
                                    row[i],
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        if (widget.rows.length > 6)
          TextButton(
            onPressed: () => setState(
              () => shown = shown >= widget.rows.length ? 6 : shown + 10,
            ),
            child: Text(
              shown >= widget.rows.length
                  ? '收起'
                  : '展开更多（$shown / ${widget.rows.length}）',
            ),
          ),
      ],
    );
  }
}

class _Plot extends StatelessWidget {
  const _Plot(this.labels, this.values, this.trend);
  final List<String> labels;
  final List<num> values;
  final bool trend;
  @override
  Widget build(BuildContext context) {
    final low = math.min(0, values.reduce(math.min));
    final high = math.max(0, values.reduce(math.max));
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      image: true,
      label: [
        for (var i = 0; i < labels.length; i++)
          '${labels[i]} ${_number(values[i])}',
      ].join('，'),
      excludeSemantics: true,
      child: Column(
        children: [
          Align(alignment: Alignment.centerLeft, child: Text(_number(high))),
          SizedBox(
            height: 124,
            width: double.infinity,
            child: CustomPaint(
              painter: _Series(
                values,
                low,
                high,
                trend,
                colors.primary,
                colors.outline,
              ),
            ),
          ),
          if (low != 0 || high != 0)
            Align(alignment: Alignment.centerLeft, child: Text(_number(low))),
          Row(
            children: [
              for (var i = 0; i < labels.length; i++)
                if (labels.length <= 5 || i == 0 || i == labels.length - 1)
                  Expanded(
                    child: Text(
                      labels[i],
                      textAlign: labels.length <= 5
                          ? TextAlign.center
                          : i == 0
                          ? TextAlign.start
                          : TextAlign.end,
                    ),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Series extends CustomPainter {
  _Series(this.values, this.low, this.high, this.trend, this.color, this.axis);
  final List<num> values;
  final num low, high;
  final bool trend;
  final Color color, axis;
  @override
  void paint(Canvas canvas, Size size) {
    final step = size.width / values.length;
    double y(num v) =>
        high == low ? size.height : (high - v) / (high - low) * size.height;
    final zero = y(0);
    canvas.drawLine(
      Offset(0, zero),
      Offset(size.width, zero),
      Paint()..color = axis,
    );
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    Offset? previous;
    for (var i = 0; i < values.length; i++) {
      final point = Offset((i + .5) * step, y(values[i]));
      if (trend) {
        if (previous != null) canvas.drawLine(previous, point, paint);
        canvas.drawCircle(point, 3, paint);
        previous = point;
      } else {
        canvas.drawRect(
          Rect.fromPoints(
            Offset(point.dx - step * .3, zero),
            point.translate(step * .3, 0),
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Series old) =>
      old.values != values ||
      old.trend != trend ||
      old.color != color ||
      old.axis != axis;
}
