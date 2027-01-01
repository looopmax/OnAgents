import 'package:flutter/material.dart';
import 'package:onagents_chat/onagents_chat.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'controller.dart';

Future<void> showGoalResult(
  BuildContext context,
  WorkspaceController state,
  ChatGoal goal, {
  int? version,
  bool historical = false,
}) => panel<void>(
  context,
  '协作成果',
  _Result(state, state.selected, goal, version, historical),
  width: 680,
);

class _Result extends StatefulWidget {
  const _Result(
    this.state,
    this.thread,
    this.goal,
    this.version,
    this.historical,
  );
  final int? version;
  final bool historical;
  final WorkspaceController state;
  final String thread;
  final ChatGoal goal;
  @override
  State<_Result> createState() => _ResultState();
}

class _ResultState extends State<_Result> {
  final request = TextEditingController();
  late int index = (widget.version ?? widget.goal.editions.length) - 1;
  bool revising = false;
  bool busy = false;
  String? error;

  @override
  void dispose() {
    request.dispose();
    super.dispose();
  }

  Future<void> send() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    final state = widget.state;
    final ok = await state.decideGoal(
      widget.thread,
      widget.goal.id,
      index + 1,
      request: revising ? request.text : null,
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() {
        busy = false;
        error = state.error.isNotEmpty ? state.error : '成果已变化，请关闭后查看最新版本。';
      });
    }
  }

  Draft draft(int i) {
    final version = widget.goal.editions[i];
    return Draft(
      version: i + 1,
      text: version.body,
      instruction: version.request,
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.state,
    builder: (context, _) {
      final state = widget.state;
      final goal = widget.goal;
      final current = widget.historical ? goal : state.goal;
      if (state.selected != widget.thread ||
          current == null ||
          current.id != goal.id) {
        return const Text('当前任务已切换，请重新打开成果。');
      }
      final total = goal.editions.length;
      final item = goal.editions[index];
      final stale =
          current.editions.length != total ||
          current.groupRevision != state.group?.revision;
      final last = index == total - 1;
      final allowed =
          !busy &&
          !widget.historical &&
          !stale &&
          last &&
          state.canDecideGoal(widget.thread, goal.id, total);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              goal.objective,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (var i = 0; i < total; i++)
                ChoiceChip(
                  label: Text('第 ${i + 1} 版'),
                  selected: index == i,
                  onSelected: busy
                      ? null
                      : (_) => setState(() {
                          index = i;
                          revising = false;
                          error = null;
                        }),
                ),
              if (index > 0 &&
                  goal.editions[index - 1].body.isNotEmpty &&
                  item.body.isNotEmpty)
                TextButton.icon(
                  icon: const Icon(Icons.compare_arrows, size: 18),
                  onPressed: () =>
                      compareDrafts(context, draft(index - 1), draft(index)),
                  label: const Text('对比上一版'),
                ),
              if (index > 1 && item.body.isNotEmpty)
                PopupMenuButton<int>(
                  tooltip: '选择对比版本',
                  onSelected: (earlier) =>
                      compareDrafts(context, draft(earlier), draft(index)),
                  itemBuilder: (_) => [
                    for (var i = 0; i < index; i++)
                      if (goal.editions[i].body.isNotEmpty)
                        PopupMenuItem<int>(
                          value: i,
                          child: Text('与第 ${i + 1} 版对比'),
                        ),
                  ],
                ),
            ],
          ),
          if (item.request.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('修改要求 · ${item.request}', style: type(13, color: subtle)),
          ],
          const SizedBox(height: 16),
          DecoratedBox(
            decoration: BoxDecoration(
              color: paper,
              border: Border.all(color: line),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SelectableText(
                item.body.isEmpty ? '本机还未收到这版成果。' : item.body,
                style: type(16, color: body, height: 1.6),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (widget.historical)
            Text(
              goal.accepted ? '历史成果 · 第 $total 版已验收' : '历史成果 · 仅供查看',
              style: type(13, color: subtle),
            )
          else if (stale)
            Text('成果或群成员已更新，请关闭后查看最新版本。', style: type(13, color: amber))
          else if (!last)
            Text('这是历史版本，只有最新版可以验收。', style: type(13, color: subtle))
          else if (current.accepted)
            Text(
              '第 $total 版已验收',
              style: type(14, color: forest, weight: FontWeight.w600),
            )
          else if (current.state == GoalState.GOAL_ACTIVE)
            Text('负责人正在修改，请等待新版。', style: type(13, color: subtle))
          else if (current.state != GoalState.GOAL_SUCCEEDED)
            Text('本次修订未完成，已保留之前的成果。', style: type(13, color: subtle))
          else if (!state.canPostGroup && !allowed)
            Text(state.groupPauseReason, style: type(13, color: amber))
          else ...[
            if (revising) ...[
              TextField(
                key: const ValueKey('revision-request'),
                controller: request,
                autofocus: true,
                maxLength: 400,
                minLines: 2,
                maxLines: 5,
                enabled: !busy,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: '修改要求',
                  hintText: '说明要保留和修改的内容',
                ),
              ),
              Text(
                '仅由负责人再生成一次，可能产生模型费用。会参考上一版的限长摘录，不会重新读取文件。',
                style: type(13, color: subtle),
              ),
            ] else
              Text(
                '验收后将锁定第 $total 版，群内所有设备都能看到结果。',
                style: type(13, color: subtle),
              ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (total < 6)
                  OutlinedButton(
                    onPressed: !allowed
                        ? null
                        : () => setState(() {
                            revising = !revising;
                            error = null;
                          }),
                    child: Text(revising ? '返回' : '要求修改'),
                  ),
                FilledButton(
                  onPressed:
                      !allowed ||
                          (revising &&
                              (request.text.trim().isEmpty ||
                                  request.text.trim().runes.length > 400))
                      ? null
                      : send,
                  child: Text(revising ? '提交修改' : '验收第 $total 版'),
                ),
              ],
            ),
          ],
          if (error != null) Text(error!, style: type(13, color: danger)),
        ],
      );
    },
  );
}
