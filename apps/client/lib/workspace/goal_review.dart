import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:onagents_chat/onagents_chat.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'controller.dart';

Future<void> showGoalReview(BuildContext context, WorkspaceController state) {
  final review = state.review;
  if (review == null) return Future.value();
  return showDialog<void>(
    context: context,
    builder: (context) => _GoalReviewDialog(
      state: state,
      accountId: state.account.id,
      thread: state.selected,
      reviewId: review.id,
    ),
  );
}

class GoalReviewProgress extends StatelessWidget {
  const GoalReviewProgress({
    super.key,
    required this.state,
    required this.compact,
  });
  final WorkspaceController state;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final review = state.review;
    if (review == null) return const SizedBox.shrink();
    final label = review.designing
        ? '正在准备审核'
        : review.error.isNotEmpty
        ? '审核准备失败'
        : '协作目标待确认';
    return Container(
      key: const ValueKey('goal-review-progress'),
      padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 16, vertical: 7),
      decoration: const BoxDecoration(
        color: Color(0xfff5f5ef),
        border: Border(bottom: BorderSide(color: line)),
      ),
      child: Row(
        children: [
          Icon(
            review.error.isNotEmpty
                ? Icons.error_outline
                : LucideIcons.shieldCheck,
            size: 16,
            color: review.error.isNotEmpty ? danger : teal,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              '$label · ${review.objective}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type(12, color: body, weight: FontWeight.w600),
            ),
          ),
          TextButton(
            onPressed: () => showGoalReview(context, state),
            style: TextButton.styleFrom(
              minimumSize: Size.zero,
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 5 : 9,
                vertical: 5,
              ),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(compact ? '审核' : '查看审核'),
          ),
        ],
      ),
    );
  }
}

class _GoalReviewDialog extends StatefulWidget {
  const _GoalReviewDialog({
    required this.state,
    required this.accountId,
    required this.thread,
    required this.reviewId,
  });
  final WorkspaceController state;
  final String accountId;
  final String thread;
  final String reviewId;

  @override
  State<_GoalReviewDialog> createState() => _GoalReviewDialogState();
}

class _GoalReviewDialogState extends State<_GoalReviewDialog> {
  UiEvent? answer;
  bool skipQuestions = false;
  bool allowOnce = false;
  bool busy = false;
  String? localError;
  String? surfaceId;
  Timer? clock;

  @override
  void initState() {
    super.initState();
    surfaceId = widget.state.review?.surface.id;
    widget.state.addListener(_changed);
    clock = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant _GoalReviewDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      oldWidget.state.removeListener(_changed);
      widget.state.addListener(_changed);
    }
  }

  void _changed() {
    if (!mounted) return;
    final current = widget.state.review;
    final newSurfaceId = current?.surface.id;
    final reviewChanged =
        current?.id != widget.reviewId ||
        widget.state.selected != widget.thread ||
        widget.state.account.id != widget.accountId ||
        newSurfaceId != surfaceId;
    setState(() {
      localError = null;
      if (reviewChanged) {
        answer = null;
        skipQuestions = false;
        allowOnce = false;
      }
      surfaceId = newSurfaceId;
    });
  }

  @override
  void dispose() {
    clock?.cancel();
    widget.state.removeListener(_changed);
    super.dispose();
  }

  GoalReview? get review {
    if (widget.state.account.id != widget.accountId ||
        widget.state.selected != widget.thread) {
      return null;
    }
    final current = widget.state.review;
    return current?.id == widget.reviewId ? current : null;
  }

  bool _isExpired(GoalReview value) =>
      value.expires != 0 &&
      DateTime.now().millisecondsSinceEpoch ~/ 1000 >= value.expires;

  Future<void> _approve(GoalReview value) async {
    if (busy ||
        value.designing ||
        value.error.isNotEmpty ||
        _isExpired(value)) {
      return;
    }
    if (value.hasSurface() && answer == null && !skipQuestions) return;
    if (value.sources.isNotEmpty && !allowOnce) return;
    setState(() {
      busy = true;
      localError = null;
    });
    final ok = await widget.state.approveGoal(
      value.id,
      answer: answer,
      allowFiles: value.sources.isNotEmpty,
      skipQuestions: skipQuestions,
    );
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        busy = false;
        localError = '审核已失效或群组状态已变化，请检查后重试。';
      });
    }
  }

  Future<void> _discard(GoalReview value) async {
    if (busy) return;
    setState(() {
      busy = true;
      localError = null;
    });
    final ok = await widget.state.discardGoal(value.id);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        busy = false;
        localError = '未能丢弃，请检查当前会话后重试。';
      });
    }
  }

  String _expiry(GoalReview value) {
    if (_isExpired(value)) return '已过期';
    if (value.expires == 0) return '有效期未知';
    final date = DateTime.fromMillisecondsSinceEpoch(
      value.expires * 1000,
    ).toLocal();
    final hh = date.hour.toString().padLeft(2, '0');
    final mm = date.minute.toString().padLeft(2, '0');
    return '至 $hh:$mm';
  }

  String _device(String id) => widget.state.memberDeviceLabel(id);

  String _scope(GoalReview value) {
    final group = widget.state.group;
    if (group == null) return '当前群组已不可用';
    final names = group.agentIds
        .map((id) {
          final agent = widget.state.findAgent(id);
          final name = agent?.member.name ?? '已移除成员';
          final backend = id.startsWith('remote/')
              ? '由该设备选择模型，可能包含云端模型'
              : switch (agent?.backend) {
                  ChatBackend.DEVICE_GGUF => '本机 GGUF 模型',
                  ChatBackend.DEVICE_API => '本机 API 模型',
                  _ => '本机默认模型',
                };
          return '$name（${_device(id)} · $backend）';
        })
        .join('、');
    return '群组：${group.name}\n成员及接收设备模型：$names\n开始后，成员模型会收到目标、已确认的回答和文字摘录。其他设备无法打开本机文件。';
  }

  Widget _answerPreview(GoalReview value) {
    final event = answer!;
    String textFor(UiAnswer item) {
      final field = value.surface.fields
          .where((candidate) => candidate.id == item.fieldId)
          .firstOrNull;
      return field == null ? '' : agentAnswerText(field, item);
    }

    return Container(
      key: const ValueKey('review-local-answer'),
      margin: const EdgeInsets.only(top: 9),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '本机待核对回复',
            style: type(12, color: forest, weight: FontWeight.w700),
          ),
          if (event.action > 0 && event.action <= value.surface.actions.length)
            Text(
              '所选操作：${value.surface.actions[event.action - 1]}',
              style: type(12, color: body),
            ),
          for (final item in event.answers) ...[
            const SizedBox(height: 5),
            Text(
              '${value.surface.fields.where((f) => f.id == item.fieldId).firstOrNull?.label ?? '回答'}：${textFor(item)}',
              style: type(12, color: body, height: 1.45),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = review;
    if (current == null) {
      return AlertDialog(
        title: const Text('目标审核已切换'),
        content: const Text('当前会话或账号已变化，请关闭此审核页。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
      );
    }
    final staleGroup = widget.state.group?.revision != current.groupRevision;
    final expired = _isExpired(current);
    final canApprove =
        !busy &&
        !current.designing &&
        current.error.isEmpty &&
        !staleGroup &&
        !expired &&
        (!current.hasSurface() || answer != null || skipQuestions) &&
        (current.sources.isEmpty || allowOnce);
    return AlertDialog(
      title: const Text('协作目标审核'),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: 260,
          maxWidth: 560,
          maxHeight: MediaQuery.sizeOf(context).height * .68,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                current.objective,
                style: type(15, color: body, weight: FontWeight.w700),
              ),
              const SizedBox(height: 9),
              Text(
                _scope(current),
                style: type(12, color: subtle, height: 1.5),
              ),
              if (current.designer.isNotEmpty)
                Text(
                  '提问成员：${widget.state.findAgent(current.designer)?.member.name ?? current.designer}',
                  style: type(12, color: subtle),
                ),
              const SizedBox(height: 8),
              Text(
                '审核有效期：${_expiry(current)}',
                style: type(12, color: expired ? danger : subtle),
              ),
              if (current.allowConsult)
                Text('本次允许一次群内求助，最多额外调用两次模型。', style: type(13, color: subtle)),
              if (current.designing) ...[
                const SizedBox(height: 16),
                const Center(child: CircularProgressIndicator()),
                const SizedBox(height: 8),
                Text(
                  '本机成员正在整理问题与资料范围，尚未发送给其他成员。',
                  style: type(13, color: subtle),
                ),
              ],
              if (current.hasSurface() &&
                  !current.designing &&
                  current.error.isEmpty &&
                  !skipQuestions &&
                  answer == null) ...[
                const SizedBox(height: 14),
                Text('本机问题', style: type(13, weight: FontWeight.w700)),
                const SizedBox(height: 5),
                Text('回答目前仅供你查看，尚未发送给成员。', style: type(12, color: subtle)),
                const SizedBox(height: 8),
                AgentSurface(
                  key: ValueKey(
                    'review-surface-${current.id}-${current.surface.id}',
                  ),
                  surface: current.surface,
                  enabled: !busy && !expired && !staleGroup,
                  onSubmit: (event) => setState(() {
                    answer = event;
                    skipQuestions = false;
                    localError = null;
                  }),
                ),
              ],
              if (current.hasSurface() &&
                  !current.designing &&
                  current.error.isEmpty) ...[
                if (answer != null) _answerPreview(current),
                if (answer != null || skipQuestions)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      skipQuestions
                          ? '已选择沿用原目标；这次回答内容不会提供给成员。'
                          : '已记录回答。确认后才会把这些信息提供给成员。',
                      style: type(12, color: forest),
                    ),
                  ),
                Wrap(
                  spacing: 4,
                  runSpacing: 0,
                  children: [
                    TextButton(
                      onPressed: busy || expired || staleGroup
                          ? null
                          : () => setState(() {
                              skipQuestions = true;
                              answer = null;
                              localError = null;
                            }),
                      child: const Text('跳过提问，沿用原目标'),
                    ),
                    if (skipQuestions)
                      TextButton(
                        onPressed: busy || expired || staleGroup
                            ? null
                            : () => setState(() {
                                skipQuestions = false;
                                answer = null;
                              }),
                        child: const Text('恢复提问'),
                      )
                    else if (answer != null)
                      TextButton(
                        onPressed: busy || expired || staleGroup
                            ? null
                            : () => setState(() {
                                answer = null;
                                localError = null;
                              }),
                        child: const Text('修改回答'),
                      ),
                  ],
                ),
              ],
              if (current.sources.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text('实际选用的文件版本', style: type(13, weight: FontWeight.w700)),
                for (final source in current.sources)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(
                      '${source.path} · ${source.bytes} 字节',
                      style: type(12, color: body),
                    ),
                  ),
              ],
              if (current.hasGroupMemory()) ...[
                const SizedBox(height: 14),
                Text(
                  '群共享记忆 · 第 ${current.groupMemory.revision} 版',
                  style: type(13, weight: FontWeight.w700),
                ),
                const SizedBox(height: 5),
                SelectableText(current.groupMemory.text),
                const SizedBox(height: 5),
                const Text('只为本次目标提供给上方成员及其模型。请核对后批准。'),
              ],
              if (current.recall) ...[
                const SizedBox(height: 14),
                Text('群目标摘录预览', style: type(13, weight: FontWeight.w700)),
                const SizedBox(height: 5),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    current.memory,
                    style: type(12, color: body, height: 1.5),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '这段内容会发送至成员模型，成员可能在回复中复述。请勿提供密码。',
                  style: type(12, color: subtle),
                ),
              ],
              if (current.sources.isNotEmpty) ...[
                const SizedBox(height: 10),
                CheckboxListTile(
                  key: const ValueKey('allow-reviewed-files-once'),
                  contentPadding: EdgeInsets.zero,
                  value: allowOnce,
                  onChanged: busy || expired || staleGroup
                      ? null
                      : (value) => setState(() => allowOnce = value ?? false),
                  title: Text(
                    '允许本机读取一次，并将文字摘录发给成员模型',
                    style: type(12, color: body),
                  ),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ],
              if (staleGroup)
                Text('群组版本已变化，请丢弃旧审核后重新准备。', style: type(12, color: danger)),
              if (expired)
                Text('审核已过期，请丢弃后重新准备。', style: type(12, color: danger)),
              if (current.error.isNotEmpty)
                Text(current.error, style: type(12, color: danger)),
              if (localError != null)
                Text(localError!, style: type(12, color: danger)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.of(context).pop(),
          child: const Text('返回群聊'),
        ),
        TextButton(
          onPressed: busy ? null : () => _discard(current),
          child: const Text('丢弃审核'),
        ),
        FilledButton(
          key: const ValueKey('approve-goal-review'),
          onPressed: canApprove ? () => _approve(current) : null,
          child: busy
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(current.sources.isEmpty ? '确认并开始协作' : '允许读取一次并开始协作'),
        ),
      ],
    );
  }
}
