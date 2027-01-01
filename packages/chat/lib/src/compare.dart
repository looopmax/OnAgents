import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

/// Compare the two saved texts only. An unchanged line that moved still
/// counts as a match. Each occurrence can be used at most once.
List<bool> changedLines(List<String> lines, List<String> other) {
  final remaining = <String, int>{};
  for (final line in other) {
    remaining.update(line.trim(), (n) => n + 1, ifAbsent: () => 1);
  }
  return lines.map((line) {
    final key = line.trim();
    if (key.isEmpty) return false;
    final count = remaining[key] ?? 0;
    if (count == 0) return true;
    remaining[key] = count - 1;
    return false;
  }).toList();
}

Future<void> compareDrafts(
  BuildContext context,
  Draft before,
  Draft after, {
  bool recheck = false,
}) {
  final oldLines = before.text.split('\n');
  final newLines = after.text.split('\n');
  final oldPanel = _TextColumn(
    label: recheck ? '核查前 · v${before.version}' : 'v${before.version}',
    lines: oldLines,
    changed: changedLines(oldLines, newLines),
    previous: true,
  );
  final newPanel = _TextColumn(
    label: recheck ? '核查后 · v${after.version}' : 'v${after.version}',
    lines: newLines,
    changed: changedLines(newLines, oldLines),
    previous: false,
  );
  return panel<void>(
    context,
    recheck ? '核查前后对比' : '版本对比',
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (recheck) ...[
          Text(
            '按目标中的引用对比两份群内成果。高亮表示文字变化，请另行核对引用和证据。',
            style: type(13, color: subtle),
          ),
          const SizedBox(height: 12),
        ],
        if (after.instruction.isNotEmpty) ...[
          Text('修改要求', style: type(13, color: subtle)),
          const SizedBox(height: 4),
          Text(after.instruction, style: type(16, height: 1.65)),
          const SizedBox(height: 18),
        ],
        LayoutBuilder(
          builder: (context, box) => box.maxWidth >= 650
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: oldPanel),
                    const SizedBox(width: 14),
                    Expanded(child: newPanel),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [oldPanel, const SizedBox(height: 12), newPanel],
                ),
        ),
        const SizedBox(height: 14),
        Text('高亮标出增删或改写的行。只调整顺序的行保持原色。', style: type(13, color: subtle)),
      ],
    ),
    width: 960,
  );
}

class _TextColumn extends StatelessWidget {
  const _TextColumn({
    required this.label,
    required this.lines,
    required this.changed,
    required this.previous,
  });
  final String label;
  final List<String> lines;
  final List<bool> changed;
  final bool previous;

  @override
  Widget build(BuildContext context) {
    final fill = previous
        ? Theme.of(context).colorScheme.tertiaryContainer
        : tint;
    final color = previous ? amber : accent;
    final count = changed.where((b) => b).length;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: paper,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Label(label, fg: color, bg: fill),
                Text(
                  previous ? '移除或改写 $count 行' : '新增或改写 $count 行',
                  style: type(13, color: subtle),
                ),
              ],
            ),
            const SizedBox(height: 15),
            SelectableText.rich(
              TextSpan(
                children: [
                  for (var i = 0; i < lines.length; i++) ...[
                    TextSpan(
                      text: lines[i],
                      style: changed[i]
                          ? TextStyle(backgroundColor: fill, color: color)
                          : null,
                    ),
                    if (i + 1 < lines.length) const TextSpan(text: '\n'),
                  ],
                ],
              ),
              style: type(15, color: body, height: 1.8),
            ),
          ],
        ),
      ),
    );
  }
}
