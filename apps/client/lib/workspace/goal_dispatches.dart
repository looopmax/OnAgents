import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'controller.dart';

/// Dispatches include interrupted reservations. A provider might never have
/// received them, so these are intentionally separate from token usage.
class GoalDispatches extends StatelessWidget {
  const GoalDispatches(this.state, this.step, {super.key});

  final WorkspaceController state;
  final GoalStep step;

  String _time(int seconds) {
    final date = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(date.hour)}:${two(date.minute)}:${two(date.second)}';
  }

  String _result(DispatchState status) => switch (status) {
    DispatchState.DISPATCH_RETURNED => '收到答复',
    DispatchState.DISPATCH_TIMEOUT => '等待超时',
    DispatchState.DISPATCH_RETIRED => '已中止',
    DispatchState.DISPATCH_FAILED => '执行失败',
    _ => '等待答复',
  };

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 6),
      dense: true,
      visualDensity: VisualDensity.compact,
      shape: const Border(),
      collapsedShape: const Border(),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      title: Text(
        '执行记录 · ${step.dispatches.length}',
        style: type(13, color: body, weight: FontWeight.w500),
      ),
      children: [
        for (final d in step.dispatches)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${d.name} · ${state.memberDeviceLabel(d.memberId)}',
                  style: type(13, color: body),
                ),
                Text(
                  '${_time(d.started)} 发出 · ${d.finished == 0 ? "截止 ${_time(d.deadline)}" : _time(d.finished)} ${_result(d.state)}',
                  style: type(12, color: muted, height: 1.45),
                ),
              ],
            ),
          ),
        Text(
          '按本机时间显示。实际用量以模型服务记录为准。',
          style: type(12, color: muted, height: 1.45),
        ),
      ],
    ),
  );
}
