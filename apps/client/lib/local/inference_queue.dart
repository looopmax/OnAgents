import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'inference_limits.dart';

class InferenceQueueList extends StatelessWidget {
  const InferenceQueueList(this.session, {this.taskId, super.key});
  final LocalSession session;
  final int? taskId;
  @override
  Widget build(BuildContext context) {
    final items =
        session.view?.inferenceQueue.rows
            .where((r) => taskId == null ? r.taskId == 0 : r.taskId == taskId)
            .toList() ??
        [];
    if (items.isEmpty) return const SizedBox.shrink();
    return ExpansionTile(
      initiallyExpanded: items.any((r) => r.paused),
      title: Text(taskId == null ? '本机等待队列 · ${items.length}' : '本任务执行预算'),
      children: [
        for (final r in items)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(r.label),
            subtitle: Text(
              [
                if (r.reason.isNotEmpty)
                  r.reason
                else if (r.taskId == 0)
                  '等待执行',
                '${limitsSummary(r.limits)} · 已预留 ${r.calls} 次',
              ].join('\n'),
            ),
            trailing: r.ended
                ? null
                : Wrap(
                    children: [
                      if (r.taskId == 0 ||
                          r.paused ||
                          session.view?.busyTask != r.taskId)
                        IconButton(
                          tooltip: '调整预算',
                          icon: const Icon(Icons.tune),
                          onPressed: session.sending
                              ? null
                              : () async {
                                  final shown =
                                      session.view?.taskRecipient.binding;
                                  final newLimits = await editInferenceLimits(
                                    context,
                                    r.limits,
                                    used: r.calls,
                                    maxSeconds: 900,
                                  );
                                  if (newLimits != null && shown != null) {
                                    await session.submit(
                                      Operation.INFERENCE_QUEUE,
                                      queueControl: InferenceQueueControl(
                                        id: r.id,
                                        revision: r.revision,
                                        confirm: true,
                                        limits: newLimits,
                                        recipient: shown,
                                      ),
                                    );
                                  }
                                },
                        ),
                      if (r.taskId == 0)
                        IconButton(
                          tooltip: '取消排队',
                          icon: const Icon(Icons.close),
                          onPressed: session.sending
                              ? null
                              : () async {
                                  if (await confirm(
                                    context,
                                    '取消排队？',
                                    r.label,
                                    '取消排队',
                                  )) {
                                    await session.submit(
                                      Operation.INFERENCE_QUEUE,
                                      queueControl: InferenceQueueControl(
                                        id: r.id,
                                        revision: r.revision,
                                        cancel: true,
                                      ),
                                    );
                                  }
                                },
                        ),
                    ],
                  ),
          ),
      ],
    );
  }
}
