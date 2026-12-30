import 'dart:async';

import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import '../workspace/controller.dart';

/// Counts come directly from the account service. Do not infer them from
/// local history, which can include private sessions or old mirror rows.
class TaskCopiesPanel extends StatefulWidget {
  const TaskCopiesPanel(this.state, this.shown, {super.key});
  final WorkspaceController state;
  final TaskSyncPolicy shown;

  @override
  State<TaskCopiesPanel> createState() => _TaskCopiesPanelState();
}

class _TaskCopiesPanelState extends State<TaskCopiesPanel> {
  ConversationView? _review;
  String _error = '';
  bool _deleting = false;
  late final String _device = widget.state.device;
  Timer? _expiry;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  Future<void> _load({ConversationView? confirmed}) async {
    _expiry?.cancel();
    if (confirmed != null) {
      if (_deleting || !identical(confirmed, _review)) return;
      setState(() {
        _deleting = true;
        _review = null;
      });
    }
    try {
      final result = await widget.state.taskCopies(
        confirmed?.taskSync ?? widget.shown,
        reviewId: confirmed?.taskCopies.reviewId,
      );
      if (!mounted) return;
      final copies = result.taskCopies;
      if (confirmed != null &&
          (copies.sessions != confirmed.taskCopies.sessions ||
              copies.events != confirmed.taskCopies.events)) {
        throw const ChatFailure('未能核对删除结果，请重新查看副本。');
      }
      setState(() => _review = result);
      if (copies.reviewId.isNotEmpty) {
        _expiry = Timer(const Duration(minutes: 2), () {
          if (mounted) setState(() => _error = '核对结果已过期，请关闭后重新查看。');
        });
      }
    } on ChatFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '暂时无法确认结果，请重新查看副本。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _review;
    final review = result?.taskCopies;
    final canDelete =
        _error.isEmpty &&
        review != null &&
        review.reviewId.isNotEmpty &&
        !review.deleted &&
        (review.sessions > 0 || review.events > 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('$_device · 当前账号', style: type(14, weight: FontWeight.w600)),
        const SizedBox(height: 14),
        if (_error.isNotEmpty)
          Text(_error, style: type(14, color: danger, height: 1.6))
        else if (review == null) ...[
          const LinearProgressIndicator(),
          const SizedBox(height: 14),
          Text(
            _deleting ? '正在等待删除结果。关闭窗口不会撤销已发出的请求。' : '正在核对这台设备上传的记录…',
            style: type(14, color: subtle),
          ),
        ] else if (review.deleted)
          Text(
            '已从云端删除 ${review.sessions} 个会话和 ${review.events} 条事件。本机记录已保留，任务同步仍然关闭。',
            style: type(14, height: 1.6),
          )
        else if (review.sessions == 0 && review.events == 0)
          Text('这台设备没有云端任务副本。', style: type(14))
        else ...[
          DecoratedBox(
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Wrap(
                spacing: 30,
                runSpacing: 8,
                children: [
                  Text(
                    '${review.sessions} 个会话',
                    style: type(18, weight: FontWeight.w600),
                  ),
                  Text(
                    '${review.events} 条事件',
                    style: type(18, weight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text('只删除这台设备上传的任务副本。操作无法撤销。', style: type(14, height: 1.6)),
          const SizedBox(height: 10),
          Text(
            '本机原件、私聊和群聊、其他设备的上传记录和已下载副本都会保留。',
            style: type(13, color: subtle, height: 1.6),
          ),
        ],
        const SizedBox(height: 20),
        if (canDelete) ...[
          FilledButton(
            key: const ValueKey('delete-task-copies'),
            style: FilledButton.styleFrom(backgroundColor: danger),
            onPressed: () => _load(confirmed: result),
            child: const Text('删除这台设备的云端副本'),
          ),
          const SizedBox(height: 6),
        ],
        TextButton(
          key: const ValueKey('close-task-copies'),
          onPressed: () => Navigator.pop(context),
          child: Text(canDelete ? '保留副本' : '关闭'),
        ),
      ],
    );
  }
}
