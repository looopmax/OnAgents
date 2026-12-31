import 'package:flutter/material.dart' hide Step;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

/// The button and its label must use the same immutable snapshot.
TaskRecipient? shownRecipient(Snapshot? view) =>
    view != null &&
        view.hasTaskRecipient() &&
        view.taskRecipient.binding.isNotEmpty &&
        view.taskRecipient.label.isNotEmpty
    ? view.taskRecipient
    : null;

class RecipientNote extends StatelessWidget {
  const RecipientNote(this.view, {super.key, this.approval});

  final Snapshot? view;
  final Task? approval;

  @override
  Widget build(BuildContext context) {
    final target = shownRecipient(view);
    final unavailable = target == null && view?.apiDefault == true;
    final api = target?.external == true;
    final action = approval == null
        ? '任务描述、会话上下文和你的回复'
        : approval!.tools.documents
        ? '资料行数、查询结果和按需读取的片段'
        : '所选资料的正文';
    final message = unavailable
        ? '无法核对模型接口。请升级并重启本机服务。'
        : api
        ? '$action会发送到这个接口。'
        : '$action由本机模型处理。';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Icon(
            unavailable
                ? LucideIcons.alertTriangle
                : api
                ? LucideIcons.globe
                : LucideIcons.monitor,
            size: 16,
            color: unavailable ? amber : subtle,
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!unavailable)
                Text(
                  '接收方 · ${target?.label ?? '本机模型'}',
                  style: type(13, weight: FontWeight.w600, height: 1.5),
                ),
              Text(
                message,
                style: type(
                  12,
                  color: unavailable ? amber : subtle,
                  height: 1.55,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

String toolName(ToolKind kind) => switch (kind) {
  ToolKind.CALCULATE => '整数计算',
  ToolKind.FIND_IN_DOCUMENT => '查找关键词',
  ToolKind.READ_LINES => '按行读取',
  _ => '未知工具',
};

String toolResult(ToolOutcome outcome) => switch (outcome) {
  ToolOutcome.TOOL_SUCCEEDED => '完成',
  ToolOutcome.TOOL_INVALID => '参数无效',
  ToolOutcome.TOOL_DENIED => '未授权',
  ToolOutcome.TOOL_OUT_OF_RANGE => '超出范围',
  ToolOutcome.TOOL_TIMED_OUT => '超时',
  ToolOutcome.TOOL_CANCELLED => '已取消',
  ToolOutcome.TOOL_BUDGET => '已达上限',
  _ => '未完成',
};

/// Only typed local metadata is rendered. No paths, queries or model data.
class ToolHistory extends StatelessWidget {
  const ToolHistory(this.task, this.session, {super.key, required this.time});
  final Task task;
  final SessionView? session;
  final String Function(int) time;

  @override
  Widget build(BuildContext context) {
    final grants =
        session?.recentEvents
            .where(
              (e) =>
                  e.taskId == task.row.id &&
                  (e.kind == SessionEventKind.GRANT_ALLOWED ||
                      e.kind == SessionEventKind.GRANT_DENIED),
            )
            .toList() ??
        <SessionEvent>[];
    if (!task.hasTools() && grants.isEmpty) return const SizedBox.shrink();
    return Column(
      key: const ValueKey('local-tool-history'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        const Divider(),
        const SizedBox(height: 16),
        Text('本机操作记录', style: type(14, weight: FontWeight.w600)),
        const SizedBox(height: 6),
        if (task.hasTools())
          Text(
            '${task.member.name}可使用${[if (task.tools.calculation) '整数计算', if (task.tools.documents) '批准资料内的查找和按行读取'].join('、')}。每轮最多 4 次。',
            style: type(12, color: subtle, height: 1.5),
          ),
        for (final event in grants)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '${time(event.created)}  ·  本机用户${event.kind == SessionEventKind.GRANT_ALLOWED ? '批准' : '拒绝'}读取',
              style: type(12, color: subtle, height: 1.5),
            ),
          ),
        for (final event in task.toolEvents) ...[
          const SizedBox(height: 12),
          Text(
            [
              toolName(event.kind),
              if (event.document != 0) '资料 ${event.document}',
              toolResult(event.outcome),
            ].join(' · '),
            style: type(
              13,
              weight: FontWeight.w600,
              color: event.outcome == ToolOutcome.TOOL_SUCCEEDED
                  ? forest
                  : amber,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            "${time(event.created)}  ·  ${event.elapsedMs == 0 ? '< 1' : event.elapsedMs} ms\n第 ${event.attempt} 次  ·  输入 ${event.inputTokens} / 输出 ${event.outputTokens} token",
            style: type(12, color: subtle, height: 1.55),
          ),
        ],
      ],
    );
  }
}
