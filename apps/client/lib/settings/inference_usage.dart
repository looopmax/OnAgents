import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';

class InferenceUsage extends StatefulWidget {
  const InferenceUsage(this.entries, {super.key});
  final List<InferenceUsageEntry> entries;
  @override
  State<InferenceUsage> createState() => _InferenceUsageState();
}

class _InferenceUsageState extends State<InferenceUsage> {
  String dimension = '成员';

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<InferenceUsageEntry>>{};
    final labels = <String, String>{};
    final duplicates = <String>{};
    final seen = <String>{};
    for (final row in widget.entries) {
      final (id, label) = switch (dimension) {
        '模型' => (row.modelId, row.model),
        '任务' => ('', row.task),
        _ => (row.memberId, row.member),
      };
      final key = id.isEmpty ? 'name:$label' : id;
      if (!labels.containsKey(key)) {
        labels[key] = label;
        if (!seen.add(label)) duplicates.add(label);
      }
      groups.putIfAbsent(key, () => []).add(row);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SegmentedButton<String>(
          segments: [
            for (final label in ['成员', '模型', '任务'])
              ButtonSegment(value: label, label: Text(label)),
          ],
          selected: {dimension},
          onSelectionChanged: (v) => setState(() => dimension = v.single),
        ),
        for (final entry in groups.entries)
          Builder(
            builder: (_) {
              var input = 0, output = 0, calls = 0, missing = 0;
              var external = false;
              for (final row in entry.value) {
                input += row.inputTokens.toInt();
                output += row.outputTokens.toInt();
                calls += row.calls;
                missing += row.missingUsage;
                external |= row.external;
              }
              final amounts = missing == calls
                  ? 'Token 用量未知'
                  : '已报告 Token：输入 $input · 输出 $output';
              return ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(labels[entry.key]!),
                leading: duplicates.contains(labels[entry.key])
                    ? Tooltip(
                        message: entry.key,
                        child: Text(
                          entry.key.startsWith('name:')
                              ? '历史'
                              : entry.key.substring(
                                  0,
                                  entry.key.length.clamp(0, 8),
                                ),
                        ),
                      )
                    : null,
                subtitle: Text(
                  [
                    '$calls 次调用 · $amounts',
                    if (missing != 0) '$missing 次尚无完整用量报告',
                    external ? '接口费用未知' : '外部模型费用为零',
                  ].join('\n'),
                ),
              );
            },
          ),
      ],
    );
  }
}
