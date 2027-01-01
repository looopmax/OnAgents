import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_ui/onagents_ui.dart';

class SettingsBlock extends StatelessWidget {
  const SettingsBlock(this.title, this.children, {super.key, this.action});
  final String title;
  final List<Widget> children;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 16),
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      border: Border.all(color: line),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: type(14, color: forest, weight: FontWeight.w700),
                    ),
                  ),
                ),
                if (action != null) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    flex: 2,
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: action,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const Divider(height: 1),
          children[i],
        ],
      ],
    ),
  );
}

class SettingsRow extends StatelessWidget {
  const SettingsRow(
    this.title,
    this.caption, {
    super.key,
    this.value,
    this.action,
    this.icon,
    this.control,
    this.valueColor,
    this.compact = false,
  });
  final String title, caption;
  final bool compact;
  final String? value;
  final Color? valueColor;
  final VoidCallback? action;
  final Widget? icon, control;

  @override
  Widget build(BuildContext context) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: type(15, weight: FontWeight.w600)),
        if (caption.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(caption, style: type(13, color: subtle, height: 1.6)),
        ],
      ],
    );
    final trailing =
        control ??
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (value != null)
              Flexible(
                child: Text(
                  value!,
                  style: type(14, color: valueColor ?? subtle),
                ),
              ),
            if (action != null) ...[
              const SizedBox(width: 9),
              Icon(LucideIcons.chevronRight, size: 16, color: muted),
            ],
          ],
        );
    return InkWell(
      onTap: action,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: EdgeInsets.symmetric(vertical: compact ? 8 : 12),
        child: LayoutBuilder(
          builder: (context, limits) {
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final inline = compact && limits.maxWidth >= 292 && scale <= 1.2;
            final stack =
                !inline &&
                (limits.maxWidth < (compact ? 480 : 380) * scale) &&
                (value != null || control != null && control is! Switch);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (icon != null) ...[icon!, const SizedBox(width: 12)],
                Expanded(
                  child: stack
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [text, const SizedBox(height: 8), trailing],
                        )
                      : text,
                ),
                if (!stack &&
                    (control != null || action != null || value != null)) ...[
                  SizedBox(width: compact ? 8 : 16),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: limits.maxWidth * (inline ? .48 : .44),
                    ),
                    child: trailing,
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
