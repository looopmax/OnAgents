import 'package:flutter/material.dart';
import 'package:onagents_chat/onagents_chat.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'controller.dart';
import 'goal_panel.dart' show editGoal;
import 'goal_source.dart';
import 'personal_templates.dart';

Future<void> showGoalResult(
  BuildContext context,
  WorkspaceController state,
  ChatGoal goal, {
  int? version,
  bool historical = false,
}) => panel<void>(
  context,
  state.agent != null ? '任务成果' : '协作成果',
  _Result(state, state.selected, goal.deepCopy(), version, historical),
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

enum _Mode { review, revise, recheck }

class _ResultState extends State<_Result> {
  final request = TextEditingController();
  late int index = (widget.version ?? widget.goal.editions.length) - 1;
  _Mode mode = _Mode.review;
  bool get rechecking => mode == _Mode.recheck;
  bool busy = false;
  String? error;

  @override
  void dispose() {
    request.dispose();
    super.dispose();
  }

  void changeMode(_Mode next) {
    setState(() {
      request.clear();
      mode = next;
      error = null;
    });
  }

  bool get currentSource {
    final state = widget.state;
    final goal = widget.goal;
    final current = state.goal;
    return !widget.historical &&
        state.group?.archived != true &&
        state.selected == widget.thread &&
        state.goalRevision == goal.groupRevision &&
        current != null &&
        current.id == goal.id &&
        current.generation == goal.generation &&
        current.editions.length == goal.editions.length &&
        current.editions.last == goal.editions.last;
  }

  Future<void> recheck() async {
    final state = widget.state;
    final goal = widget.goal;
    final total = goal.editions.length;
    final issue = request.text.trim();
    if (busy ||
        !currentSource ||
        !state.canStartGoal ||
        !state.canDecideGoal(widget.thread, goal.id, total) ||
        index != total - 1 ||
        issue.isEmpty ||
        issue.runes.length > 400) {
      return;
    }
    setState(() => busy = true);
    final started = await editGoal(
      context,
      state,
      recheck: GoalSource(goal.id, total),
      initialObjective:
          '待核查的原文与疑点：$issue\n'
          '请依据本次提供的证据重新核查。需要读取文件时须重新获得授权。'
          '逐项列出原结论、原依据、新依据及出处、差异和修正后的结论。'
          '缺少证据时标记为待核实，不要把原稿当作证据。',
    );
    if (!mounted) return;
    if (started) {
      Navigator.pop(context);
    } else {
      setState(() => busy = false);
    }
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
      request: mode == _Mode.revise ? request.text : null,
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
      final source = GoalSource.parse(goal.objective);
      final stale = !widget.historical && !currentSource;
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
              source == null
                  ? goal.objective
                  : goal.objective.substring(source.marker.length),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (source != null && source.id != goal.id && item.body.isNotEmpty)
            CompareGoalSource(
              state: state,
              goal: goal,
              version: index + 1,
              source: source,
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
                      : (_) {
                          index = i;
                          changeMode(_Mode.review);
                        },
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
            Text('成果或成员已更新，请关闭后查看最新版本。', style: type(13, color: amber))
          else if (!last)
            Text('这是历史版本，只有最新版可以验收。', style: type(13, color: subtle))
          else if (current.accepted)
            Text(
              '第 $total 版已验收',
              style: type(14, color: forest, weight: FontWeight.w600),
            )
          else if (current.state == GoalState.GOAL_ACTIVE)
            Text(
              goal.steps.length == 1 ? '正在修改，请等待新版。' : '负责人正在修改，请等待新版。',
              style: type(13, color: subtle),
            )
          else if (current.state != GoalState.GOAL_SUCCEEDED)
            Text('本次修订未完成，已保留之前的成果。', style: type(13, color: subtle))
          else if (!state.canPostGoal && !allowed)
            Text(state.groupPauseReason, style: type(13, color: amber))
          else ...[
            if (mode != _Mode.review) ...[
              TextField(
                key: ValueKey(
                  rechecking ? 'recheck-request' : 'revision-request',
                ),
                controller: request,
                autofocus: true,
                maxLength: 400,
                minLines: 2,
                maxLines: 5,
                enabled: !busy,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: rechecking ? '待核查的原文与疑点' : '修改要求',
                  hintText: rechecking
                      ? '粘贴需要核查的原文，并说明疑点或补充依据'
                      : '说明需要修改的内容和期望的结果',
                ),
              ),
              Text(
                rechecking
                    ? state.agent != null
                          ? '下一步可编辑核查目标，补充证据。开始后，原稿将转为只读。'
                          : '下一步可编辑新目标并重新选择资料。开始后，原稿将转为只读，不会自动验收。'
                    : goal.steps.length == 1
                    ? '成员会根据上一版摘录修改成果，不会重新读取文件，可能产生模型费用。'
                    : '仅由负责人根据上一版摘录修改成果，不重新分工或读取文件，可能产生模型费用。',
                style: type(13, color: subtle),
              ),
            ] else
              Text(
                state.group?.homeDeviceId.isNotEmpty != true
                    ? '验收后将锁定第 $total 版。'
                    : '验收后将锁定第 $total 版，群内所有设备都能看到结果。',
                style: type(13, color: subtle),
              ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (mode == _Mode.review) ...[
                  if (total < 6)
                    OutlinedButton(
                      onPressed: allowed
                          ? () => changeMode(_Mode.revise)
                          : null,
                      child: const Text('修改成果'),
                    ),
                  OutlinedButton(
                    onPressed: allowed && state.canStartGoal
                        ? () => changeMode(_Mode.recheck)
                        : null,
                    child: const Text('重新核查'),
                  ),
                  FilledButton(
                    onPressed: allowed ? send : null,
                    child: Text('验收第 $total 版'),
                  ),
                ] else ...[
                  OutlinedButton(
                    onPressed: busy ? null : () => changeMode(_Mode.review),
                    child: const Text('返回'),
                  ),
                  FilledButton(
                    onPressed:
                        !allowed ||
                            request.text.trim().isEmpty ||
                            request.text.trim().runes.length > 400 ||
                            (rechecking && !state.canStartGoal)
                        ? null
                        : rechecking
                        ? recheck
                        : send,
                    child: Text(rechecking ? '编辑核查目标' : '提交修改'),
                  ),
                ],
              ],
            ),
          ],
          if (last &&
              !stale &&
              current.accepted &&
              current.state == GoalState.GOAL_SUCCEEDED)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.bookmark_add_outlined),
                label: const Text('保存为个人模板'),
                onPressed: () => savePersonalTemplate(
                  context,
                  state.personalTemplates,
                  current,
                ),
              ),
            ),
          if (error != null) Text(error!, style: type(13, color: danger)),
        ],
      );
    },
  );
}
