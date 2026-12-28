import 'package:flutter/material.dart' hide Action;
import 'package:lucide_icons/lucide_icons.dart';

import 'design.dart';

Future<T?> panel<T>(
  BuildContext context,
  String title,
  Widget content, {
  double width = 460,
  bool scrollBody = true,
}) {
  return showDialog<T>(
    context: context,
    builder: (context) {
      final short = MediaQuery.sizeOf(context).height < 520;
      return Dialog(
        insetPadding: EdgeInsets.symmetric(
          horizontal: 14,
          vertical: short ? 8 : 24,
        ),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: short
                    ? const EdgeInsets.fromLTRB(22, 2, 12, 2)
                    : const EdgeInsets.fromLTRB(22, 15, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: type(20, weight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(LucideIcons.x),
                    ),
                  ],
                ),
              ),
              const Divider(),
              Flexible(
                child: scrollBody
                    ? SingleChildScrollView(
                        padding: const EdgeInsets.all(22),
                        child: content,
                      )
                    : content,
              ),
            ],
          ),
        ),
      );
    },
  );
}

class FormBlock extends StatelessWidget {
  const FormBlock(this.label, this.child, {super.key});
  final String label;
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: type(13, color: body, weight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        child,
      ],
    ),
  );
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String hint,
  String label,
) async =>
    await panel<bool>(
      context,
      title,
      Builder(
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(hint, style: type(14, color: body, height: 1.7)),
            const SizedBox(height: 22),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: danger),
              onPressed: () => Navigator.pop(context, true),
              child: Text(label),
            ),
          ],
        ),
      ),
      width: 385,
    ) ??
    false;
