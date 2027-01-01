import 'package:flutter/material.dart' hide Action;
import 'package:lucide_icons_flutter/lucide_icons.dart';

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
      final media = MediaQuery.of(context);
      final short = media.size.height - media.viewInsets.bottom < 520;
      // iOS keyboard transitions can report a negative inset for a frame.
      // Dialog adds the inset to its animated padding, which must stay
      // non-negative. Keep a stable subtree so a focused form is not reset.
      final insets = media.viewInsets;
      return MediaQuery(
        data: insets.isNonNegative
            ? media
            : media.copyWith(
                viewInsets: EdgeInsets.fromLTRB(
                  insets.left.clamp(0.0, double.infinity),
                  insets.top.clamp(0.0, double.infinity),
                  insets.right.clamp(0.0, double.infinity),
                  insets.bottom.clamp(0.0, double.infinity),
                ),
              ),
        child: Dialog(
          insetPadding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: media.size.height < 520 ? 8 : 24,
          ),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width),
            child: LayoutBuilder(
              builder: (context, bounds) {
                final gutter = bounds.maxWidth < 400 ? 16.0 : 24.0;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // iOS can temporarily leave less space than the close
                    // button alone. Keep the header bounded through that frame
                    // without replacing the focused form or moving its state.
                    Container(
                      constraints: BoxConstraints(
                        maxHeight: bounds.maxHeight * .65,
                      ),
                      decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(color: line)),
                      ),
                      padding: short
                          ? EdgeInsetsDirectional.fromSTEB(gutter, 2, 8, 2)
                          : EdgeInsetsDirectional.fromSTEB(gutter, 12, 8, 12),
                      child: Row(
                        children: [
                          Expanded(
                            // Keep space for the form even if the title alone
                            // exceeds the keyboard-reduced height.
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxHeight: bounds.maxHeight * .4,
                              ),
                              child: SingleChildScrollView(
                                primary: false,
                                child: Semantics(
                                  header: true,
                                  child: Text(
                                    title,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleLarge,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: '关闭',
                            onPressed: () => Navigator.pop(context),
                            icon: Icon(LucideIcons.x),
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: scrollBody
                          ? SingleChildScrollView(
                              padding: EdgeInsets.all(gutter),
                              child: content,
                            )
                          : content,
                    ),
                  ],
                );
              },
            ),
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
