import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:onagents_ui/onagents_ui.dart';

class SettingsPaneLead extends StatelessWidget {
  const SettingsPaneLead(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Text(text, style: type(13, color: subtle, height: 1.55)),
  );
}

class SettingsCard extends StatelessWidget {
  const SettingsCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(22),
    this.color = Colors.white,
    this.borderColor = line,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;
  final Color borderColor;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: borderColor),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0a163a33),
          blurRadius: 22,
          offset: Offset(0, 8),
        ),
      ],
    ),
    child: child,
  );
}

class SettingsBanner extends StatelessWidget {
  const SettingsBanner({super.key, required this.text, this.ok = true})
    : assert(text.length > 0);

  final String text;
  final bool ok;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: ok ? tint : danger.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: ok ? accent : danger),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(
            ok ? LucideIcons.check : LucideIcons.info,
            size: 16,
            color: ok ? accent : danger,
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: SelectableText(
            text,
            style: type(12.5, color: ok ? accent : danger, height: 1.55),
          ),
        ),
      ],
    ),
  );
}

class SettingsFieldLabel extends StatelessWidget {
  const SettingsFieldLabel(this.label, {super.key, this.trailing});
  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: type(13, color: body, weight: FontWeight.w600),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class SettingsInfoRow extends StatelessWidget {
  const SettingsInfoRow(
    this.label,
    this.value, {
    super.key,
    this.selectable = false,
    this.valueColor,
  });

  final String label;
  final String value;
  final bool selectable;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 112,
          child: Text(label, style: type(13, color: subtle)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: selectable
              ? SelectableText(
                  value,
                  style: type(13, color: valueColor ?? body, height: 1.5),
                )
              : Text(
                  value,
                  style: type(13, color: valueColor ?? body, height: 1.5),
                ),
        ),
      ],
    ),
  );
}
