import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import '../local/inference_limits.dart';
import 'controller.dart';
import 'goal_step_inputs.dart';

Future<bool> adjustGoalDialog(
  BuildContext context,
  WorkspaceController state,
  ChatGoal goal,
) async {
  final resume = goal.paused || goal.state == GoalState.GOAL_FAILED;
  return await panel<bool>(
        context,
        resume ? '从未完成步骤继续' : '暂停协作',
        _Adjust(state, state.selected, goal, resume),
        width: 520,
      ) ??
      false;
}

class _Adjust extends StatefulWidget {
  const _Adjust(this.state, this.thread, this.goal, this.resume);
  final WorkspaceController state;
  final String thread;
  final ChatGoal goal;
  final bool resume;
  @override
  State<_Adjust> createState() => _AdjustState();
}

class _AdjustState extends State<_Adjust> {
  final instruction = TextEditingController();
  final completion = TextEditingController();
  bool dependenciesOnly = false;
  int slot = 0;
  String target = '';
  bool confirmed = false;
  bool sending = false;
  InferenceRunLimits? limits;
  String? error;

  @override
  void dispose() {
    instruction.dispose();
    completion.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (sending) return;
    setState(() {
      sending = true;
      error = null;
    });
    final state = widget.state;
    final ok = await state.adjustGoal(
      widget.thread,
      widget.goal.id,
      GoalAdjustment(
        generation: widget.goal.generation,
        executionLimits: limits,
        confirmLimits: limits != null,
        resume: widget.resume,
        confirmCost: confirmed,
        step: slot,
        target: target,
        assignment: instruction.text.trim(),
        contract: slot != 0 && widget.goal.steps[slot - 1].hasContract()
            ? GoalStepContract(
                dependenciesOnly: dependenciesOnly,
                completion: completion.text.trim(),
              )
            : null,
      ),
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        sending = false;
        error = state.error.isEmpty ? '进度已变化，请重新核对。' : state.error;
      });
    }
  }

  Widget preview() {
    final goal = widget.goal;
    final index = slot - 1;
    final before = goal.steps[index];
    final edits = <String>[];
    void difference(String label, String oldValue, String newValue) {
      edits.add('$label：$oldValue → $newValue');
    }

    if (before.memberId != target) {
      String member(String id, String name) =>
          '$name · ${widget.state.memberDeviceLabel(id)} ($id)';
      difference(
        '负责人',
        member(before.memberId, before.name),
        member(target, widget.state.findAgent(target)?.member.name ?? target),
      );
    }
    if (before.assignment != instruction.text.trim()) {
      difference('目标', before.assignment, instruction.text.trim());
    }
    if (before.hasContract()) {
      if (before.contract.dependenciesOnly != dependenciesOnly) {
        difference(
          '输入范围',
          goalInputLabel(goal, index),
          goalInputLabel(goal, index, dependenciesOnly: dependenciesOnly),
        );
      }
      if (before.contract.completion != completion.text.trim()) {
        difference('完成条件', before.contract.completion, completion.text.trim());
      }
    }
    final affected = <int>{if (edits.isNotEmpty) index};
    final rows = <Widget>[
      Text('计划变更预览', style: type(14, weight: FontWeight.w600)),
    ];
    for (var i = 0; i < goal.steps.length; i++) {
      final step = goal.steps[i];
      final String impact;
      if (i == index && edits.isNotEmpty) {
        impact = edits.join('\n');
      } else if (step.resultSeq != 0) {
        impact = '保留已交付成果';
      } else if (goalDependencies(goal, i).any(affected.contains)) {
        affected.add(i);
        impact = '使用调整后的前置产物再执行';
      } else {
        impact = goal.steps.length == 1 ? '继续执行目标' : '按原分工继续';
      }
      rows.add(
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Text(
            '第 ${i + 1} 步 · ${step.name}\n$impact',
            style: type(13, color: body),
          ),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.state,
    builder: (context, _) {
      final state = widget.state;
      final goal = widget.goal;
      final live = state.goal;
      if (state.selected != widget.thread ||
          live?.id != goal.id ||
          live?.generation != goal.generation ||
          !state.mayAdjust(goal)) {
        return const Text('进度或成员已变化，请关闭后重新查看进度。');
      }
      final remaining = goal.steps.where((s) => s.resultSeq == 0).length;
      final changes = <int>[
        if (goal.steps.isNotEmpty && goal.steps.first.resultSeq > 0)
          for (var i = 1; i < goal.steps.length - 1; i++)
            if (goal.steps[i].resultSeq == 0 &&
                (!goal.hasConsultation() || goal.consultation.asker != i))
              i + 1,
      ];
      final needsAnswer =
          goal.hasConsultation() && goal.consultation.answerSeq == 0;
      final extra = needsAnswer
          ? 1
          : goal.allowConsult &&
                !goal.hasConsultation() &&
                goal.editions.isEmpty
          ? 2
          : 0;
      final enabled =
          state.ready &&
          !sending &&
          (!widget.resume ||
              (confirmed &&
                  (!goal.error.startsWith("预算暂停") || limits != null) &&
                  state.canPostGoal &&
                  (slot == 0 ||
                      (instruction.text.trim().isNotEmpty &&
                          instruction.text.trim().runes.length <= 160 &&
                          (!goal.steps[slot - 1].hasContract() ||
                              (completion.text.trim().isNotEmpty &&
                                  completion.text.trim().runes.length <= 96)) &&
                          state.canAddressMember(target)))));
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(goal.objective, style: type(15, weight: FontWeight.w600)),
          const SizedBox(height: 10),
          if (!widget.resume)
            Text(
              '暂停会中止正在执行的步骤，保留已交付的成果。已产生的费用无法撤销。继续时不会重新读取原始文件。',
              style: type(14, color: body, height: 1.6),
            )
          else ...[
            Text(
              state.isDirectGoal
                  ? '继续执行预计需要 1 次调用，不会重新读取原始文件。'
                  : '保留已完成的 ${goal.steps.length - remaining} 步。本次剩余分工预计需要 ${remaining + extra} 次调用。不会重新读取原始文件。',
              style: type(14, color: body, height: 1.6),
            ),
            if (widget.state.book.supportsInferenceQueue)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('调整执行预算'),
                subtitle: Text(
                  limits != null
                      ? limitsSummary(limits!)
                      : goal.hasExecutionLimits()
                      ? limitsSummary(goal.executionLimits)
                      : '沿用默认调用和时间上限',
                ),
                onTap: sending
                    ? null
                    : () async {
                        final used = goal.steps.fold<int>(
                          goal.preparationCalls,
                          (n, s) => n + s.attempts,
                        );
                        final changed = await editInferenceLimits(
                          context,
                          limits ??
                              (goal.hasExecutionLimits()
                                  ? goal.executionLimits
                                  : InferenceRunLimits(
                                      calls: (used + remaining + extra).clamp(
                                        1,
                                        48,
                                      ),
                                      seconds: 1200,
                                    )),
                          used: used,
                        );
                        if (mounted && changed != null) {
                          setState(() {
                            limits = changed;
                            confirmed = false;
                          });
                        }
                      },
              ),
            if (changes.isNotEmpty) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                key: const ValueKey('goal-change-step'),
                decoration: const InputDecoration(labelText: '分工调整'),
                initialValue: slot,
                isExpanded: true,
                items: [
                  const DropdownMenuItem(value: 0, child: Text('沿用当前分工')),
                  for (final n in changes)
                    DropdownMenuItem(
                      value: n,
                      child: Text(
                        '第 $n 步 · ${goal.steps[n - 1].name}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: sending
                    ? null
                    : (value) => setState(() {
                        slot = value ?? 0;
                        target = slot == 0 ? '' : goal.steps[slot - 1].memberId;
                        instruction.text = slot == 0
                            ? ''
                            : goal.steps[slot - 1].assignment;
                        completion.text = slot == 0
                            ? ''
                            : goal.steps[slot - 1].contract.completion;
                        dependenciesOnly =
                            slot != 0 &&
                            goal.steps[slot - 1].contract.dependenciesOnly;
                        confirmed = false;
                      }),
              ),
            ],
            if (slot != 0) ...[
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                key: ValueKey('goal-change-member-$slot'),
                decoration: const InputDecoration(labelText: '执行成员和设备'),
                isExpanded: true,
                initialValue: target,
                items: [
                  for (final id in state.group!.agentIds)
                    DropdownMenuItem(
                      value: id,
                      enabled: state.canAddressMember(id),
                      child: Text(
                        '${state.findAgent(id)?.member.name ?? "成员已不可用"} · ${state.memberDeviceLabel(id)}${state.memberOnline(id) ? "" : " · 离线"}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: sending
                    ? null
                    : (value) => setState(() {
                        target = value ?? '';
                        confirmed = false;
                      }),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('goal-change-instruction'),
                controller: instruction,
                enabled: !sending,
                maxLength: 160,
                minLines: 2,
                maxLines: 4,
                onChanged: (_) => setState(() => confirmed = false),
                decoration: const InputDecoration(labelText: '本步任务'),
              ),
              if (goal.steps[slot - 1].hasContract()) ...[
                DropdownButtonFormField<bool>(
                  key: ValueKey('goal-inputs-$slot'),
                  initialValue: dependenciesOnly,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '输入范围'),
                  items: const [
                    DropdownMenuItem(value: true, child: Text('仅目标与前置产物')),
                    DropdownMenuItem(value: false, child: Text('含可用群聊与已批准资料')),
                  ],
                  onChanged: sending
                      ? null
                      : (value) => setState(() {
                          dependenciesOnly = value == true;
                          confirmed = false;
                        }),
                ),
                TextField(
                  key: const ValueKey('goal-change-completion'),
                  controller: completion,
                  maxLength: 96,
                  enabled: !sending,
                  onChanged: (_) => setState(() => confirmed = false),
                  decoration: const InputDecoration(labelText: '本步完成条件'),
                ),
              ],
              const SizedBox(height: 12),
              preview(),
            ],
            CheckboxListTile(
              key: const ValueKey('goal-confirm-cost'),
              contentPadding: EdgeInsets.zero,
              title: Text(
                slot == 0 ? '我确认继续执行可能产生额外费用' : '我已核对变更和后续影响，并确认继续执行可能产生额外费用',
                style: type(14, weight: FontWeight.w600),
              ),
              subtitle: Text(
                '本目标还可恢复 ${3 - goal.resumes} 次。',
                style: type(13, color: subtle),
              ),
              value: confirmed,
              onChanged: sending
                  ? null
                  : (v) => setState(() => confirmed = v == true),
            ),
          ],
          if (error != null) Text(error!, style: type(13, color: danger)),
          const SizedBox(height: 15),
          FilledButton(
            key: const ValueKey('goal-adjust-submit'),
            onPressed: enabled ? submit : null,
            child: Text(widget.resume ? '确认并继续' : '确认暂停'),
          ),
        ],
      );
    },
  );
}
