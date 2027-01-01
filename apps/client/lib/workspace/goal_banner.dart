import 'package:flutter/material.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'pane_layout.dart';

/// Review and execution occupy the same slot above the conversation.
class GoalBanner extends StatelessWidget {
  const GoalBanner({
    super.key,
    required this.icon,
    required this.tone,
    required this.summary,
    required this.actions,
    this.progress,
  });

  final IconData icon;
  final Color tone;
  final String summary;
  final List<Widget> actions;
  final double? progress;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final narrow = bounds.maxWidth < 495;
      final large = MediaQuery.textScalerOf(context).scale(14) > 18;
      final short = MediaQuery.sizeOf(context).height < 420;
      final stacked = narrow && large && !short;
      final label = Row(
        children: [
          Icon(icon, color: tone, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Tooltip(
                  message: summary,
                  child: Text(
                    summary,
                    maxLines: short ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: type(13, color: body, weight: FontWeight.w600),
                  ),
                ),
                if (progress != null) ...[
                  const SizedBox(height: 4),
                  LinearProgressIndicator(
                    value: progress,
                    minHeight: 4,
                    color: tone,
                    backgroundColor: line,
                    borderRadius: BorderRadius.circular(2),
                    semanticsLabel: '目标完成进度',
                  ),
                ],
              ],
            ),
          ),
        ],
      );
      return Container(
        padding: EdgeInsets.symmetric(
          horizontal: narrow ? 16 : 24,
          vertical: stacked ? 8 : 4,
        ),
        decoration: BoxDecoration(
          color: surface,
          border: Border(bottom: BorderSide(color: line)),
        ),
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: threadMeasure),
            child: TextButtonTheme(
              data: TextButtonThemeData(
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  padding: EdgeInsets.symmetric(horizontal: narrow ? 4 : 12),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  foregroundColor: forest,
                  textStyle: type(14, weight: FontWeight.w600),
                ),
              ),
              child: stacked
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        label,
                        Wrap(alignment: WrapAlignment.end, children: actions),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(child: label),
                        const SizedBox(width: 8),
                        ...actions,
                      ],
                    ),
            ),
          ),
        ),
      );
    },
  );
}
