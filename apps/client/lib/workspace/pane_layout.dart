import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_ui/onagents_ui.dart';

const threadMeasure = 856.0;

// Keep the title baselines aligned, including with nonlinear font scaling.
double paneHeaderHeight(BuildContext context) {
  final scaler = MediaQuery.textScalerOf(context);
  final content = (scaler.scale(16) + scaler.scale(12)) * 1.45 + 16;
  return content < 60 ? 60 : content.ceilToDouble();
}

class InspectorHeader extends StatelessWidget {
  const InspectorHeader(
    this.title,
    this.close, {
    super.key,
    this.tooltip = '关闭侧栏',
  });

  final String title, tooltip;
  final VoidCallback close;

  @override
  Widget build(BuildContext context) => Container(
    height: paneHeaderHeight(context),
    padding: const EdgeInsetsDirectional.only(start: 24, end: 12),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: line)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type(16, weight: FontWeight.w600),
            ),
          ),
        ),
        IconButton(
          tooltip: tooltip,
          onPressed: close,
          icon: const Icon(LucideIcons.x, size: 18),
        ),
      ],
    ),
  );
}
