import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:onagents_ui/onagents_ui.dart';

class SettingsBlock extends StatelessWidget {
  const SettingsBlock(this.title, this.children, {super.key, this.action});
  final String title;
  final List<Widget> children;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 33),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 13),
            child: Row(
              children: [
                Expanded(
                  child: Text(title, style: type(14, weight: FontWeight.w700)),
                ),
                ?action,
              ],
            ),
          ),
          const Divider(),
        ],
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const Divider(),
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
    this.valueColor = subtle,
  });
  final String title, caption;
  final String? value;
  final Color valueColor;
  final VoidCallback? action;
  final Widget? icon, control;

  @override
  Widget build(BuildContext context) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: type(15, weight: FontWeight.w600)),
        if (caption.isNotEmpty) ...[
          const SizedBox(height: 5),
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
                  style: type(14, color: valueColor),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 2,
                ),
              ),
            if (action != null) ...[
              const SizedBox(width: 9),
              const Icon(LucideIcons.chevronRight, size: 16, color: muted),
            ],
          ],
        );
    return InkWell(
      onTap: action,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: LayoutBuilder(
          builder: (context, limits) {
            final stack =
                limits.maxWidth < 380 &&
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
                  const SizedBox(width: 18),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: limits.maxWidth * .44,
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
