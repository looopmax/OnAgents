import 'package:flutter/material.dart';
import 'package:onagents_ui/onagents_ui.dart';

/// Keep resource and network values readable when a column is too narrow
/// for the user's text size.
class DeviceMetrics extends StatelessWidget {
  const DeviceMetrics(this.items, {super.key});

  final List<({String label, String value, Color color})> items;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final inline =
          constraints.maxWidth >=
          items.length * (MediaQuery.textScalerOf(context).scale(12) * 7 + 16);
      return Container(
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(10),
        ),
        padding: const EdgeInsets.all(12),
        child: Flex(
          direction: inline ? Axis.horizontal : Axis.vertical,
          spacing: 8,
          crossAxisAlignment: inline
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.stretch,
          children: [
            for (final item in items)
              if (inline)
                Expanded(child: _metric(item, true))
              else
                _metric(item, false),
          ],
        ),
      );
    },
  );

  Widget _metric(
    ({String label, String value, Color color}) item,
    bool inline,
  ) {
    final label = Text(item.label, style: type(12, color: subtle));
    final value = Text(
      item.value,
      style: type(16, color: item.color, weight: FontWeight.w700),
    );
    return Semantics(
      container: true,
      child: inline
          ? Column(children: [label, const SizedBox(height: 4), value])
          : Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [label, value],
            ),
    );
  }
}
