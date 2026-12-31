import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

import '../local/inference_limits.dart';
import 'controller.dart';
import 'goal_adjustment.dart';
import 'goal_dispatches.dart';
import 'goal_result.dart';
import 'goal_review.dart';
import 'goal_step_inputs.dart';
import 'group_activity.dart';

Future<bool> editGoal(BuildContext context, WorkspaceController state) async =>
    await panel<bool>(context, '提交协作目标', _GoalEditor(state), width: 520) ??
    false;

class _GoalEditor extends StatefulWidget {
  const _GoalEditor(this.state);
  final WorkspaceController state;

  @override
  State<_GoalEditor> createState() => _GoalEditorState();
}

class _GoalEditorState extends State<_GoalEditor> {
  final objective = TextEditingController();
  String? error;
  bool busy = false;
  bool askLocal = false;
  bool allowConsult = false;
  InferenceRunLimits? limits;
  bool recall = false;
  int noteRevision = 0;
  bool get needsReview =>
      askLocal || recall || paths.isNotEmpty || noteRevision != 0;
  List<String> paths = const [];

  @override
  void dispose() {
    objective.dispose();
    super.dispose();
  }

  ChatGroup? get group => widget.state.group;
  List<String> get members => group?.agentIds ?? const [];
  ChatAgent? get lead => widget.state.findAgent(group?.lead ?? '');
  ChatAgent? get localDesigner {
    final localLead = lead;
    if (localLead != null && !localLead.id.startsWith('remote/')) {
      return localLead;
    }
    return widget.state.book.agents.firstOrNull;
  }

  bool get canAskLocally {
    final designer = localDesigner;
    return widget.state.canPrepareGoal &&
        designer != null &&
        widget.state.agentReady(designer);
  }

  bool get validObjective {
    final text = objective.text.trim();
    return text.isNotEmpty && text.runes.length <= 600;
  }

  Future<void> _start() async {
    if (!validObjective || busy) return;
    if (noteRevision != 0 &&
        noteRevision != widget.state.groupMemory?.revision) {
      setState(() {
        error = '共享记忆已变化，请重新选择。';
        noteRevision = 0;
      });
      return;
    }
    final options = GoalOptions(
      ask: askLocal,
      recall: recall,
      paths: paths,
      groupMemoryRevision: noteRevision,
    );
    final useReview = needsReview;
    if (useReview ? !widget.state.canPrepareGoal : !widget.state.canStartGoal) {
      return;
    }
    setState(() {
      error = null;
      busy = true;
    });
    final ok = useReview
        ? await widget.state.prepareGoal(
            objective.text.trim(),
            options,
            allowConsult: allowConsult,
            limits: limits,
          )
        : await widget.state.startGoal(
            objective.text.trim(),
            allowConsult: allowConsult,
            limits: limits,
          );
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        busy = false;
        error = '目标未能开始，请检查群组状态后重试。';
      });
    }
  }

  Future<void> _chooseFiles() async {
    if (busy || !widget.state.canPrepareGoal) return;
    final chosen = await chooseDocuments();
    if (!mounted || chosen.isEmpty) return;
    final unique = chosen.toSet().toList();
    final supported = unique.every((path) {
      final lower = path.toLowerCase();
      return lower.endsWith('.md') || lower.endsWith('.txt');
    });
    if (unique.length > 3 || !supported) {
      setState(() => error = '请选择 1 到 3 个 Markdown 或文本文件。');
      return;
    }
    setState(() {
      paths = unique;
      error = null;
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        widget.state.book.supportsGoalControls
            ? '负责人安排分工和依赖关系。独立步骤可在不同设备并行，最后由负责人汇总。'
            : '负责人分配工作，成员依次提交成果，最后由负责人汇总。',
        style: type(14, color: subtle, height: 1.55),
      ),
      const SizedBox(height: 16),
      TextField(
        key: const ValueKey('goal-objective'),
        controller: objective,
        autofocus: true,
        minLines: 3,
        maxLines: 6,
        maxLength: 600,
        enabled: !busy,
        onChanged: (_) => setState(() => error = null),
        decoration: const InputDecoration(
          labelText: '团队目标',
          hintText: '例如，为儿童天文展设计一个有趣的开场活动',
          alignLabelWithHint: true,
        ),
      ),
      const SizedBox(height: 13),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('协作安排', style: type(14, weight: FontWeight.w700)),
            const SizedBox(height: 9),
            Text(
              lead == null
                  ? '负责人：当前群组负责人'
                  : '负责人：${lead!.member.name} · ${widget.state.memberDeviceLabel(lead!.id)}',
              style: type(13, color: body),
            ),
            const SizedBox(height: 7),
            Text(
              members.isEmpty
                  ? '成员：当前群组成员'
                  : '成员：${members.map(_memberLabel).join('、')}',
              style: type(13, color: body),
            ),
            const SizedBox(height: 7),
            Text(
              '分工预计调用：${members.length + 1 + (askLocal ? 1 : 0) + (allowConsult ? 2 : 0)} 次${askLocal ? '（含本机提问）' : ''}',
              style: type(13, color: body),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      if (widget.state.book.supportsInferenceQueue)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('执行预算与优先级'),
          subtitle: Text(
            limits == null ? '普通优先级 · 默认调用预算 · 20 分钟' : limitsSummary(limits!),
          ),
          onTap: busy
              ? null
              : () async {
                  final value = await editInferenceLimits(
                    context,
                    limits ??
                        InferenceRunLimits(
                          calls:
                              members.length +
                              1 +
                              (askLocal ? 1 : 0) +
                              (allowConsult ? 2 : 0),
                          seconds: 1200,
                        ),
                  );
                  if (mounted && value != null) setState(() => limits = value);
                },
        ),
      if (widget.state.book.supportsGoalControls)
        CheckboxListTile(
          key: const ValueKey('goal-consult'),
          value: allowConsult,
          onChanged: busy
              ? null
              : (value) => setState(() => allowConsult = value == true),
          contentPadding: EdgeInsets.zero,
          title: Text('允许成员向同伴求助', style: type(14, weight: FontWeight.w600)),
          subtitle: Text(
            '每个目标限一次，问题和答复在群内可见。额外最多调用两次模型。',
            style: type(12, color: subtle),
          ),
        ),
      if (widget.state.canPrepareGoal || needsReview)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('可选准备与审核', style: type(13, weight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                '全部默认关闭；不选时直接开始。准备后的审核须在 10 分钟内确认。',
                style: type(12, color: subtle),
              ),
              const SizedBox(height: 5),
              Material(
                type: MaterialType.transparency,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CheckboxListTile(
                      key: const ValueKey('goal-ask-local'),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: askLocal,
                      onChanged: !busy && canAskLocally
                          ? (value) => setState(() => askLocal = value ?? false)
                          : null,
                      title: Text('先由本机成员提问', style: type(13, color: body)),
                      subtitle: Text(
                        canAskLocally
                            ? '目标会交给${localDesigner!.member.name}所用的设备模型（可能使用设备配置的 API）；回答先供你核对。'
                            : '需要本机成员和可用的本机模型。',
                        style: type(11, color: subtle),
                      ),
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                    if (widget.state.groupMemory case final note?
                        when note.text.isNotEmpty)
                      CheckboxListTile(
                        key: const ValueKey('goal-group-memory'),
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        value:
                            noteRevision != 0 && noteRevision == note.revision,
                        onChanged: !busy && widget.state.canPrepareGoal
                            ? (value) => setState(
                                () => noteRevision = value == true
                                    ? note.revision
                                    : 0,
                              )
                            : null,
                        title: const Text('本次引用群共享记忆'),
                        subtitle: Text(
                          note.text,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    CheckboxListTile(
                      key: const ValueKey('goal-recall'),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: recall,
                      onChanged: !busy && widget.state.canPrepareGoal
                          ? (value) => setState(() => recall = value ?? false)
                          : null,
                      title: Text('引用已完成群目标摘录', style: type(13, color: body)),
                      subtitle: Text(
                        '摘录会发给成员模型，可能被复述；请勿提供密码。',
                        style: type(11, color: subtle),
                      ),
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('goal-choose-files'),
                      onPressed: !busy && widget.state.canPrepareGoal
                          ? _chooseFiles
                          : null,
                      icon: Icon(LucideIcons.fileText, size: 15),
                      label: Text(
                        paths.isEmpty
                            ? '选择本机资料（最多 3 个）'
                            : '已选择 ${paths.length} 个本机资料',
                      ),
                    ),
                  ),
                  if (paths.isNotEmpty)
                    IconButton(
                      key: const ValueKey('goal-clear-files'),
                      tooltip: '清除已选资料',
                      onPressed: busy
                          ? null
                          : () => setState(() => paths = const []),
                      icon: Icon(LucideIcons.x, size: 16),
                    ),
                ],
              ),
              if (paths.isNotEmpty) ...[
                for (final path in paths)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      path.replaceAll('\\', '/').split('/').last,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type(11, color: body),
                    ),
                  ),
                Text(
                  '准备时核验实际版本和大小，总计上限 12 KiB。本机路径和未选资料不会发送给成员。',
                  style: type(11, color: subtle, height: 1.45),
                ),
              ],
              if (!widget.state.canPrepareGoal)
                Text('请先恢复连接或关闭已选的准备选项。', style: type(11, color: subtle)),
            ],
          ),
        ),
      const SizedBox(height: 10),
      Text(
        widget.state.controlsOtherHosts
            ? '本机负责调度，智能体在各自的设备上执行。请保持应用在前台，以便传递任务和接收结果。此次协作不会授予工具权限。'
            : '直接开始只使用群聊内容和成员已有的能力，不会授予工具权限。',
        style: type(12, color: subtle, height: 1.55),
      ),
      if (error != null) ...[
        const SizedBox(height: 8),
        Text(error!, style: type(13, color: danger)),
      ],
      const SizedBox(height: 18),
      Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          TextButton(
            onPressed: busy ? null : () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            key: const ValueKey('start-goal'),
            onPressed:
                busy ||
                    !(needsReview
                        ? widget.state.canPrepareGoal
                        : widget.state.canStartGoal) ||
                    !validObjective
                ? null
                : _start,
            icon: busy
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(LucideIcons.play, size: 16),
            label: Text(needsReview ? '准备并审核' : '开始协作'),
          ),
        ],
      ),
    ],
  );

  String _memberLabel(String id) {
    final member = widget.state.findAgent(id);
    if (member == null) return '成员 · ${widget.state.memberDeviceLabel(id)}';
    final status = widget.state.memberStatus(id, showHostBusy: false);
    return '${member.member.name} · ${widget.state.memberDeviceLabel(id)} · $status';
  }
}

class GoalProgress extends StatelessWidget {
  const GoalProgress({super.key, required this.state, required this.compact});
  final WorkspaceController state;
  final bool compact;

  Color _statusColor(ChatGoal goal) => switch (goal.state) {
    GoalState.GOAL_SUCCEEDED => forest,
    GoalState.GOAL_FAILED => danger,
    GoalState.GOAL_STOPPED => subtle,
    _ => teal,
  };

  Future<void> _details(BuildContext context, ChatGoal goal) {
    final thread = state.selected;
    final accountId = state.account.id;
    final goalId = goal.id;
    return showDialog<void>(
      context: context,
      builder: (context) => ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final current = state.goal;
          if (state.account.id != accountId ||
              state.selected != thread ||
              current?.id != goalId) {
            return AlertDialog(
              title: const Text('协作分工'),
              content: const Text('当前会话已切换，此协作目标不再显示。'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('关闭'),
                ),
              ],
            );
          }
          return AlertDialog(
            title: const Text('协作分工'),
            content: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: 260,
                maxWidth: 500,
                maxHeight: MediaQuery.sizeOf(context).height * .62,
              ),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      current!.objective,
                      style: type(14, color: body, height: 1.55),
                    ),
                    const SizedBox(height: 12),
                    if (current.hasExecutionLimits())
                      Text(limitsSummary(current.executionLimits)),
                    if (state.book.groupQueue.isNotEmpty)
                      ExpansionTile(
                        title: Text(
                          '本机群任务队列 · ${state.book.groupQueue.length}',
                        ),
                        children: [
                          for (final (i, item) in state.book.groupQueue.indexed)
                            ListTile(
                              title: Text(item.objective),
                              trailing: IconButton(
                                tooltip: '停止此群目标',
                                icon: const Icon(Icons.stop_circle_outlined),
                                onPressed: () async {
                                  if (await confirm(
                                    context,
                                    '停止此群目标？',
                                    item.objective,
                                    '确认停止',
                                  )) {
                                    await state.cancelQueuedGoal(item);
                                  }
                                },
                              ),
                              subtitle: Text(
                                item.paused
                                    ? '已暂停'
                                    : item.running
                                    ? '执行中'
                                    : '等待第 ${i + 1} 位${item.urgent ? " · 高优先" : ""}',
                              ),
                            ),
                        ],
                      ),
                    if (current.hasConsultation()) ...[
                      Text(
                        '群内求助 · ${current.consultation.answerSeq == 0 ? "等待答复" : "已答复"}',
                        style: type(13, color: forest, weight: FontWeight.w600),
                      ),
                      Text(
                        '${current.steps.elementAtOrNull(current.consultation.asker)?.name ?? "成员"} → ${state.findAgent(current.consultation.helperId)?.member.name ?? "同伴"} · ${current.consultation.question}',
                        style: type(13, color: body),
                      ),
                    ],
                    for (var i = 0; i < current.steps.length; i++)
                      _step(current, i),
                    if (current.error.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        '说明：${current.error}',
                        style: type(12, color: danger),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              if (state.mayAdjust(current))
                FilledButton(
                  key: const ValueKey('goal-adjust'),
                  onPressed: !state.ready
                      ? null
                      : () async {
                          final ok = await adjustGoalDialog(
                            context,
                            state,
                            current,
                          );
                          if (ok && context.mounted) {
                            Navigator.of(context).pop();
                          }
                        },
                  child: Text(
                    current.paused || current.state == GoalState.GOAL_FAILED
                        ? '调整并继续'
                        : '暂停协作',
                  ),
                ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('关闭'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _step(ChatGoal goal, int index) {
    final step = goal.steps[index];
    final current = goal.current;
    final failedHere = step.dispatches.isEmpty
        ? index == current
        : const {
            DispatchState.DISPATCH_FAILED,
            DispatchState.DISPATCH_TIMEOUT,
          }.contains(step.dispatches.last.state);
    final status = step.resultSeq != 0
        ? '已完成'
        : goal.paused
        ? '已暂停'
        : goal.state == GoalState.GOAL_ACTIVE &&
              (step.pendingSeq != 0 ||
                  (goal.generation == 0 && index == current))
        ? GroupActivity(state).goalNeedsSync
              ? '待同步'
              : '进行中'
        : goal.state == GoalState.GOAL_FAILED && failedHere
        ? '失败'
        : goal.state == GoalState.GOAL_FAILED
        ? '待恢复'
        : goal.state == GoalState.GOAL_STOPPED && index == current
        ? '已中止'
        : goal.state == GoalState.GOAL_STOPPED && index > current
        ? '未执行'
        : '等待中';
    final icon = status == '已完成'
        ? LucideIcons.checkCircle2
        : status == '失败'
        ? Icons.error_outline
        : status == '已中止'
        ? Icons.stop_circle_outlined
        : status == '进行中'
        ? Icons.hourglass_top
        : Icons.circle_outlined;
    final color = status == '失败'
        ? danger
        : status == '已完成'
        ? forest
        : status == '已中止' || status == '未执行'
        ? subtle
        : status == '进行中'
        ? teal
        : muted;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${step.name} · ${state.memberDeviceLabel(step.memberId)}',
                  style: type(14, weight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Text(
                  '${_role(step.role)} · $status',
                  style: type(12, color: color),
                ),
                if (step.requires.isNotEmpty)
                  Text(
                    step.requires.every((i) => i == 0)
                        ? '可独立执行'
                        : '依赖第 ${step.requires.where((i) => i > 0).map((i) => i + 1).join("、")} 步',
                    style: type(12, color: subtle),
                  ),
                if (step.assignment.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    '目标：${step.assignment}',
                    style: type(13, color: body, height: 1.45),
                  ),
                ],
                Text(
                  '输入范围：${goalInputLabel(goal, index)}',
                  style: type(12, color: subtle),
                ),
                Text(
                  step.hasContract()
                      ? '完成条件：${step.contract.completion}'
                      : '完成条件：旧计划未记录',
                  style: type(12, color: subtle),
                ),
                if (step.dispatches.isNotEmpty) GoalDispatches(state, step),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _role(GoalRole role) => switch (role) {
    GoalRole.GOAL_PLAN => '规划',
    GoalRole.GOAL_CONTRIBUTE => '协作',
    GoalRole.GOAL_SYNTHESIZE => '汇总',
    _ => '成员',
  };

  @override
  Widget build(BuildContext context) {
    if (state.review != null) {
      return GoalReviewProgress(state: state, compact: compact);
    }
    final goal = state.goal;
    if (goal == null) return const SizedBox.shrink();
    final total = goal.steps.length;
    final cursor = goal.current.clamp(0, total).toInt();
    final completed = goal.generation == 0
        ? cursor
        : goal.steps.where((s) => s.resultSeq != 0).length;
    final running = goal.steps.where((s) => s.pendingSeq > 0).length;
    final active = goal.state == GoalState.GOAL_ACTIVE;
    final currentStep = active && cursor < total ? goal.steps[cursor] : null;
    final summary = goal.paused
        ? '协作已暂停 · $completed/$total'
        : active && running > 1
        ? '$running 项并行中 · $completed/$total'
        : active && goal.hasConsultation() && goal.consultation.answerSeq == 0
        ? '同伴求助中 · $completed/$total'
        : active && GroupActivity(state).goalNeedsSync
        ? '协作进度待同步 · $completed/$total'
        : currentStep == null
        ? switch (goal.state) {
            GoalState.GOAL_SUCCEEDED when goal.accepted =>
              '第 ${goal.editions.length} 版已验收',
            GoalState.GOAL_SUCCEEDED when goal.editions.isNotEmpty =>
              '第 ${goal.editions.length} 版待验收',
            GoalState.GOAL_SUCCEEDED => '协作完成 · $completed/$total',
            GoalState.GOAL_FAILED => '协作失败 · $completed/$total',
            GoalState.GOAL_STOPPED => '协作已中止 · $completed/$total',
            _ => '协作处理中 · $completed/$total',
          }
        : '${currentStep.name} · ${state.memberDeviceLabel(currentStep.memberId)} · ${_role(currentStep.role)} · $completed/$total';
    final progress = total == 0 ? 0.0 : completed / total;
    return Container(
      key: const ValueKey('goal-progress'),
      padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 16, vertical: 7),
      decoration: BoxDecoration(
        color: surface,
        border: Border(bottom: BorderSide(color: line)),
      ),
      child: Row(
        children: [
          Icon(Icons.alt_route, size: 16, color: _statusColor(goal)),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              summary,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type(12, color: body, weight: FontWeight.w600),
            ),
          ),
          SizedBox(
            width: compact ? 35 : 70,
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 4,
              color: _statusColor(goal),
              backgroundColor: const Color(0xffdce8de),
            ),
          ),
          const SizedBox(width: 5),
          TextButton(
            onPressed: () => _details(context, goal),
            style: TextButton.styleFrom(
              minimumSize: Size.zero,
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 5 : 9,
                vertical: 5,
              ),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(compact ? '分工' : '查看分工'),
          ),
          if (goal.editions.isNotEmpty)
            TextButton(
              key: const ValueKey('goal-result'),
              onPressed: () => showGoalResult(context, state, goal),
              style: TextButton.styleFrom(
                minimumSize: Size.zero,
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 5 : 9,
                  vertical: 5,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(compact ? '成果' : '查看成果'),
            ),
          if (state.canStopGoal)
            IconButton(
              tooltip: '停止协作',
              onPressed: () async {
                await state.stopGoal();
              },
              icon: Icon(LucideIcons.square, size: 15),
              constraints: const BoxConstraints.tightFor(width: 32, height: 32),
              padding: EdgeInsets.zero,
            ),
        ],
      ),
    );
  }
}
