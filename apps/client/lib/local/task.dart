import 'dart:async';

import 'package:flutter/material.dart' hide Step;
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_chat/onagents_chat.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

import '../devices/devices.dart';
import 'setup.dart';
import 'inference_limits.dart';
import 'inference_queue.dart';
import 'task_tools.dart';
import '../workspace/scoped_tool_access.dart';
import '../workspace/controller.dart';
import '../settings/attachments.dart';

String phaseLabel(Stage stage) => switch (stage) {
  Stage.WAITING => '等待授权',
  Stage.NEEDS_INPUT => '等待回复',
  Stage.RUNNING => '正在生成',
  Stage.REVIEW => '待验收',
  Stage.ACCEPTED => '已验收',
  Stage.DECLINED => '已拒绝',
  Stage.CANCELLED => '已取消',
  _ => '生成中断',
};

String dateLabel(int seconds) {
  final time = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${time.month} 月 ${time.day} 日  ${two(time.hour)}:${two(time.minute)}';
}

/// Kept in memory by the local workbench, separately for every recipient.
class LocalEntry {
  String goal = '';
  bool requestInput = false;
  bool useTools = false;
  InferenceRunLimits? limits;
  final files = <String>[];
}

class TeamPortrait extends StatelessWidget {
  const TeamPortrait(this.team, {super.key, this.size = 34});
  final Team team;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Stack(
      children: [
        Align(
          alignment: Alignment.topLeft,
          child: Avatar(team.researcher.avatar, size: size * .59),
        ),
        Align(
          alignment: Alignment.topRight,
          child: Avatar(team.reviewer.avatar, size: size * .59),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Avatar(team.editor.avatar, size: size * .64),
        ),
      ],
    ),
  );
}

class NewLocalTask extends StatefulWidget {
  const NewLocalTask(
    this.session, {
    required this.onStarted,
    this.team,
    required this.entry,
    super.key,
  });
  final LocalSession session;
  final VoidCallback onStarted;
  final Team? team;
  final LocalEntry entry;
  @override
  State<NewLocalTask> createState() => _NewLocalTaskState();
}

class _NewLocalTaskState extends State<NewLocalTask> {
  late final goal = TextEditingController(text: widget.entry.goal)
    ..addListener(_saveText);
  List<String> get files => widget.entry.files;

  void _saveText() => widget.entry.goal = goal.text;

  @override
  void dispose() {
    goal.dispose();
    super.dispose();
  }

  Future<void> attach() async {
    try {
      final chosen = await chooseDocuments();
      if (!mounted || chosen.isEmpty) return;
      final merged = {...files, ...chosen};
      if (merged.length > 3) {
        _notice(context, '每项任务最多选择三份资料。');
        return;
      }
      setState(
        () => files
          ..clear()
          ..addAll(merged),
      );
    } catch (_) {
      if (mounted) _notice(context, '无法打开文件选择器。');
    }
  }

  Future<void> submit(TaskRecipient? recipient, bool useTools) async {
    if (await widget.session.submit(
          Operation.START,
          executionLimits: widget.session.view?.hasInferenceQueue() == true
              ? widget.entry.limits ??
                    InferenceRunLimits(calls: 12, seconds: 900)
              : null,
          team: widget.team,
          requestInput: widget.entry.requestInput,
          tools: useTools
              ? TaskTools(calculation: true, documents: files.isNotEmpty)
              : null,
          expectedRecipient: recipient?.binding,
          text: goal.text.trim(),
          paths: List.of(files),
        ) &&
        mounted) {
      if (widget.session.lastStartQueued) {
        goal.clear();
      } else {
        widget.onStarted();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final team = widget.team;
    final member = team?.editor ?? session.view!.member;
    final recipient = shownRecipient(session.view);
    final canUseTools =
        team == null &&
        recipient != null &&
        session.view!.capabilities.taskTools;
    final canVerify = recipient != null || !session.view!.apiDefault;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(
          MediaQuery.sizeOf(context).width < 550 ? 16 : 24,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 696),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: team == null
                    ? Avatar(member.avatar, size: 56)
                    : Wrap(
                        spacing: 16,
                        runSpacing: 12,
                        children: [
                          for (final (role, profile) in [
                            ('资料员', team.researcher),
                            ('审校', team.reviewer),
                            ('编辑', team.editor),
                          ])
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Avatar(profile.avatar, size: 42),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        profile.name,
                                        style: type(
                                          15,
                                          weight: FontWeight.w600,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                        maxLines: 1,
                                      ),
                                      Text(
                                        role,
                                        style: type(12, color: subtle),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: 16),
              Text(
                team == null
                    ? '今天交给${member.name}什么任务？'
                    : '想让${team.name}一起做什么？',
                style: type(27, weight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                team == null
                    ? member.instructions
                    : '${team.researcher.name}摘录原文并回答${team.reviewer.name}的提问，${team.editor.name}根据摘录和问答完成初稿。',
                style: type(15, color: subtle),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 24),
              DecoratedBox(
                decoration: _sheet,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: goal,
                        autofocus: true,
                        minLines: 4,
                        maxLines: 9,
                        maxLength: 1500,
                        style: type(16, height: 1.65),
                        decoration: const InputDecoration(
                          hintText: '描述目标、要求和希望收到的成果…',
                          counterText: '',
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 8,
                          ),
                        ),
                      ),
                      if (files.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              for (final path in files)
                                Tooltip(
                                  message: path,
                                  child: InputChip(
                                    label: Text(
                                      path.split('/').last,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    avatar: Icon(
                                      LucideIcons.fileText,
                                      size: 16,
                                    ),
                                    onDeleted: () =>
                                        setState(() => files.remove(path)),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        runSpacing: 8,
                        children: [
                          TextButton.icon(
                            onPressed: files.length == 3 ? null : attach,
                            icon: Icon(LucideIcons.paperclip, size: 18),
                            label: Text(files.isEmpty ? '选择资料' : '继续添加'),
                          ),
                          ValueListenableBuilder(
                            valueListenable: goal,
                            builder: (context, value, _) => FilledButton.icon(
                              onPressed:
                                  value.text.trim().isEmpty ||
                                      (team != null && files.isEmpty) ||
                                      !canVerify ||
                                      session.sending ||
                                      (session.working &&
                                          session.view?.hasInferenceQueue() !=
                                              true)
                                  ? null
                                  : () => submit(
                                      recipient,
                                      canUseTools && widget.entry.useTools,
                                    ),
                              icon: const Icon(LucideIcons.arrowUp, size: 18),
                              label: Text(
                                session.working &&
                                        session.view?.hasInferenceQueue() ==
                                            true
                                    ? '加入队列'
                                    : '发起任务',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                session.working
                    ? '本机正在处理另一项工作，完成后即可发起新任务。'
                    : team != null
                    ? '请选 1–3 份 UTF-8 的 .txt 或 .md 文件，共 12 KiB 以内。批准后才会读取，每版调用模型 4 次。'
                    : '可选 1–3 份 UTF-8 的 .txt 或 .md 文件，共 12 KiB 以内。批准后才会读取。',
                style: type(13, color: subtle),
              ),
              const SizedBox(height: 12),
              RecipientNote(session.view),
              const SizedBox(height: 8),
              if (session.view?.hasInferenceQueue() == true) ...[
                const Divider(height: 24),
                InferenceQueueList(session),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('执行预算与优先级'),
                  subtitle: Text(
                    limitsSummary(
                      widget.entry.limits ??
                          InferenceRunLimits(calls: 12, seconds: 900),
                    ),
                  ),
                  onTap: () async {
                    final edited = await editInferenceLimits(
                      context,
                      widget.entry.limits ??
                          InferenceRunLimits(calls: 12, seconds: 900),
                      maxSeconds: 900,
                    );
                    if (edited != null && mounted) {
                      setState(() => widget.entry.limits = edited);
                    }
                  },
                ),
              ],
              if (canUseTools)
                SwitchListTile.adaptive(
                  key: const ValueKey('use-task-tools'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '使用本机工具',
                    style: type(14, weight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    files.isEmpty
                        ? '允许成员按需做整数计算。每轮最多 4 次，每次会追加一次模型调用。'
                        : '允许整数计算和资料查找。批准后按需发送片段，每轮最多 4 次，每次会追加一次模型调用。',
                    style: type(12, color: subtle, height: 1.5),
                  ),
                  value: widget.entry.useTools,
                  onChanged: (value) =>
                      setState(() => widget.entry.useTools = value),
                ),
              InputPreference(
                value: widget.entry.requestInput,
                onChanged: (value) =>
                    setState(() => widget.entry.requestInput = value),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

BoxDecoration get _sheet => BoxDecoration(
  color: paper,
  border: Border.all(color: line),
  borderRadius: BorderRadius.circular(14),
  boxShadow: const [
    BoxShadow(color: Color(0x0e183e31), blurRadius: 25, offset: Offset(0, 6)),
  ],
);

void _notice(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

class LocalTaskPage extends StatefulWidget {
  const LocalTaskPage(this.session, this.task, {super.key, this.workspace});
  final LocalSession session;
  final Task task;
  final WorkspaceController? workspace;
  @override
  State<LocalTaskPage> createState() => _LocalTaskPageState();
}

class _LocalTaskPageState extends State<LocalTaskPage> {
  int? chosen;
  Task get task => widget.task;
  LocalSession get session => widget.session;
  bool get enabled => session.online && !session.sending;
  Stage get stage => task.row.stage;

  @override
  void didUpdateWidget(LocalTaskPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.task.drafts.length != task.drafts.length) chosen = null;
  }

  Future<void> revise() async {
    final displayed = task;
    final view = session.view;
    final recipient = shownRecipient(view);
    var text = '';
    final edit = await panel<String>(
      context,
      '要求修改',
      StatefulBuilder(
        builder: (context, update) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              autofocus: true,
              minLines: 3,
              maxLines: 6,
              maxLength: 800,
              decoration: const InputDecoration(hintText: '例如，把风险和下一步放在前面'),
              onChanged: (v) => update(() => text = v),
            ),
            if (view?.apiDefault == true) RecipientNote(view),
            if (displayed.sources.isNotEmpty)
              Text('修改需要再次授权读取原资料。旧版本仍可查看。', style: type(13, color: subtle)),
            const SizedBox(height: 16),
            FilledButton(
              onPressed:
                  text.trim().isEmpty ||
                      (view?.apiDefault == true && recipient == null)
                  ? null
                  : () => Navigator.pop(context, text.trim()),
              child: const Text('提交修改意见'),
            ),
          ],
        ),
      ),
    );
    if (mounted && edit != null) {
      await session.submit(
        Operation.REVISE,
        target: displayed,
        text: edit,
        expectedRecipient: recipient?.binding,
      );
    }
  }

  Future<void> cancel() async {
    final displayed = task;
    final yes = await confirm(
      context,
      '取消这项任务？',
      '将停止生成，保留已有版本和任务记录。取消后不能继续此任务。',
      '确认取消',
    );
    if (mounted && yes) {
      await session.submit(Operation.CANCEL, target: displayed);
    }
  }

  Future<void> export(Draft draft) async {
    final output = '${draft.text}\n';
    try {
      final saved = await saveMarkdown(
        'OnAgents-${task.row.id}-v${draft.version}.md',
        output,
      );
      if (!saved) return;
      if (mounted) _notice(context, '已导出 v${draft.version}。');
    } catch (_) {
      if (mounted) _notice(context, '未能保存文件，请检查位置与写入权限。');
    }
  }

  Widget _files({bool full = false}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final file in task.sources)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.only(top: 2),
                child: Icon(LucideIcons.fileText, size: 17, color: accent),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      file.path.split('/').last,
                      style: type(14, weight: FontWeight.w600),
                    ),
                    if (full)
                      SelectableText(file.path, style: type(12, color: subtle)),
                    Text('${file.bytes} 字节', style: type(12, color: subtle)),
                  ],
                ),
              ),
            ],
          ),
        ),
    ],
  );

  Widget _approval() {
    final displayed = task;
    final view = session.view;
    final recipient = shownRecipient(view);
    final canVerify =
        recipient != null ||
        (view?.apiDefault == false && !displayed.hasTools());
    return DecoratedBox(
      decoration: _sheet,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(LucideIcons.shieldCheck, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '申请读取资料',
                    style: type(17, weight: FontWeight.w700),
                  ),
                ),
                Label('只读'),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              task.hasTeam()
                  ? '允许资料员${task.team.researcher.name}为本次${task.drafts.isEmpty ? '任务' : '改稿'}读取下列文件？'
                        '审校${task.team.reviewer.name}和编辑${task.team.editor.name}通过摘录和问答协作。'
                        '${task.drafts.isEmpty ? '' : '编辑还会参考上一版和修改意见。'}'
                        '最多共享 8 段原文，每段不超过 96 个字符。文件路径、摘录、问答和成果会保存在本机。本次最多调用 4 次。'
                  : '允许${task.member.name}为本次${task.drafts.isEmpty ? '任务' : '改稿'}读取下列文件？成果与文件路径会保存在本机。',
              style: type(14, color: body, height: 1.7),
            ),
            const SizedBox(height: 12),
            RecipientNote(view, approval: displayed),
            const SizedBox(height: 8),
            Text(
              displayed.tools.documents
                  ? '只允许本轮生成。按行读取每次最多返回 3 行，每轮最多调用 4 次工具。重试和改稿时需要重新批准。'
                  : '只允许本轮生成。重试和改稿时需要重新批准。',
              style: type(12, color: subtle, height: 1.5),
            ),
            const SizedBox(height: 12),
            DecoratedBox(
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: _files(full: true),
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 10,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: enabled
                      ? () => session.submit(Operation.DECLINE, target: task)
                      : null,
                  child: const Text('拒绝'),
                ),
                FilledButton.icon(
                  onPressed:
                      enabled && canVerify && session.ready && !session.working
                      ? () => session.submit(
                          Operation.APPROVE,
                          target: displayed,
                          expectedRecipient: recipient?.binding,
                        )
                      : null,
                  icon: Icon(LucideIcons.check, size: 17),
                  label: const Text('允许本次'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _result() {
    final draft = task.drafts[(chosen ?? task.drafts.length) - 1];
    final latest = draft.version == task.drafts.length;
    return DecoratedBox(
      decoration: _sheet,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 6,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      stage == Stage.ACCEPTED && latest ? '已验收的成果' : '任务草稿',
                      style: type(17, weight: FontWeight.w700),
                    ),
                    if (task.drafts.length > 1)
                      PopupMenuButton<int>(
                        tooltip: '查看其他版本',
                        initialValue: draft.version,
                        itemBuilder: (_) => [
                          for (final d in task.drafts.reversed)
                            PopupMenuItem(
                              value: d.version,
                              child: Text(
                                'v${d.version}   ${dateLabel(d.created)}',
                              ),
                            ),
                        ],
                        onSelected: (v) => setState(() => chosen = v),
                        child: Label('v${draft.version}  ▾'),
                      )
                    else
                      Label('v${draft.version}'),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (draft.version > 1)
                      TextButton.icon(
                        onPressed: () => compareDrafts(
                          context,
                          task.drafts[draft.version - 2],
                          draft,
                        ),
                        icon: Icon(LucideIcons.columns, size: 16),
                        label: const Text('对比上一版'),
                      ),
                    IconButton(
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: draft.text),
                        );
                        if (mounted) _notice(context, '已复制 v${draft.version}。');
                      },
                      tooltip: '复制正文',
                      icon: Icon(LucideIcons.copy, size: 18),
                    ),
                    IconButton(
                      onPressed: () => export(draft),
                      tooltip: '导出 Markdown',
                      icon: Icon(LucideIcons.download, size: 19),
                    ),
                  ],
                ),
              ],
            ),
            if (draft.turns.isNotEmpty) ...[
              const SizedBox(height: 12),
              TeamTimeline(task: task, draft: draft),
              const SizedBox(height: 8),
            ],
            if (draft.instruction.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '修改要求 · ${draft.instruction}',
                  style: type(13, color: subtle),
                ),
              ),
            const SizedBox(height: 14),
            AgentReply(draft.text, style: type(16, color: body, height: 1.78)),
            const SizedBox(height: 22),
            Divider(),
            const SizedBox(height: 14),
            Text(
              '${dateLabel(draft.created)}  ·  输入 ${draft.inputTokens} / 输出 ${draft.outputTokens} token',
              style: type(12, color: subtle),
            ),
            if (stage == Stage.REVIEW && latest) ...[
              const SizedBox(height: 16),
              if (task.budgetExhausted)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    '剩余调用次数或时间不足以改稿。仍可验收本版，或取消后新建任务。',
                    style: type(13, color: subtle),
                  ),
                ),
              Wrap(
                alignment: WrapAlignment.end,
                runSpacing: 8,
                spacing: 10,
                children: [
                  OutlinedButton(
                    onPressed:
                        enabled &&
                            session.ready &&
                            !session.working &&
                            !task.budgetExhausted
                        ? revise
                        : null,
                    child: const Text('要求修改'),
                  ),
                  FilledButton.icon(
                    onPressed: enabled
                        ? () => session.submit(Operation.ACCEPT, target: task)
                        : null,
                    icon: Icon(LucideIcons.check, size: 17),
                    label: Text('验收 v${draft.version}'),
                  ),
                ],
              ),
            ] else if (!latest)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => setState(() => chosen = null),
                  child: const Text('返回最新版本'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _interaction() {
    final displayed = task;
    final view = session.view;
    final recipient = shownRecipient(view);
    if (!displayed.hasInteraction() || !displayed.interaction.hasSurface()) {
      return const Text('无法读取交互内容，请重新连接。');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (view?.apiDefault == true) RecipientNote(view),
        AgentSurface(
          key: ValueKey(displayed.interaction.surface.id),
          surface: displayed.interaction.surface,
          submitting: session.sending,
          enabled:
              enabled &&
              session.ready &&
              !session.working &&
              (recipient != null || view?.apiDefault != true),
          onSubmit: (event) => session.submit(
            Operation.SUBMIT_INPUT,
            target: displayed,
            uiEvent: event,
            expectedRecipient: recipient?.binding,
          ),
        ),
      ],
    );
  }

  Widget _status(TaskRecipient? recipient) => switch (stage) {
    Stage.NEEDS_INPUT => _interaction(),
    Stage.WAITING => _approval(),
    Stage.RUNNING => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (task.step == Step.DESIGN)
          Text('成员正在根据目标准备问题…', style: type(16, color: body))
        else if (task.hasTeam())
          TeamTimeline(task: task),
        if (task.step != Step.DESIGN &&
            (!task.hasTeam() || task.partial.isNotEmpty)) ...[
          if (task.hasTeam()) const SizedBox(height: 14),
          Text(
            task.hasTools()
                ? '正在处理第 ${task.attempts} 次模型请求，已调用 ${task.toolEvents.length} 次工具…'
                : task.partial.isEmpty
                ? '正在等待模型响应…'
                : '${task.partial} ▍',
            style: type(16, color: body, height: 1.7),
          ),
        ],
        const SizedBox(height: 16),
        const LinearProgressIndicator(minHeight: 2),
        const SizedBox(height: 10),
        Text('本机服务正在处理，关闭窗口后仍会继续。', style: type(13, color: subtle)),
      ],
    ),
    Stage.DECLINED || Stage.INTERRUPTED => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          stage == Stage.DECLINED ? '本次申请已拒绝，没有读取文件。' : task.error,
          style: type(15, color: body),
        ),
        const SizedBox(height: 12),
        if (session.view?.apiDefault == true && !task.budgetExhausted)
          RecipientNote(session.view),
        if (task.budgetExhausted)
          Text('剩余调用次数或时间不足以重试。请取消当前任务后新建任务。', style: type(13, color: subtle))
        else
          OutlinedButton(
            onPressed:
                enabled &&
                    session.ready &&
                    !session.working &&
                    (recipient != null || session.view?.apiDefault != true)
                ? () => session.submit(
                    Operation.RETRY,
                    target: task,
                    expectedRecipient: recipient?.binding,
                  )
                : null,
            child: Text(task.sources.isEmpty ? '重新生成' : '重新申请读取'),
          ),
      ],
    ),
    Stage.CANCELLED => Text('任务已取消，不会继续生成。', style: type(15, color: subtle)),
    _ => const SizedBox.shrink(),
  };

  Widget _details() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Landscape(height: 116),
      const SizedBox(height: 19),
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 8,
        runSpacing: 8,
        children: [
          Text('任务详情', style: type(16, weight: FontWeight.w700)),
          Label(phaseLabel(stage), dot: true),
        ],
      ),
      const SizedBox(height: 13),
      Text(dateLabel(task.row.created), style: type(13, color: subtle)),
      const SizedBox(height: 16),
      if (session.view?.hasSession() == true)
        SessionInfo(session.view!.session),
      Text('模型请求 · ${task.attempts} / 12 次调用', style: type(13, color: subtle)),
      ExecutionDevice(task: task, session: session),
      ToolHistory(task, session.view?.session, time: dateLabel),
      const SizedBox(height: 16),
      Divider(),
      const SizedBox(height: 16),
      Text(
        '任务资料 · ${task.sources.length} 份',
        style: type(14, weight: FontWeight.w600),
      ),
      if (task.sources.isNotEmpty) ...[
        _files(),
        Text(
          task.hasTeam() ? '仅资料员可读取原件。核对用的摘录随版本保存。' : '文件内容只用于本次批准的生成。',
          style: type(12, color: subtle),
        ),
      ] else
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            session.view?.session.acceptedTurns != 0 &&
                    task.row.id != task.row.sessionId
                ? '沿用本次会话已验收的内容，未读取附件。'
                : '使用任务描述、你的回答和修改记录，未读取附件。',
            style: type(13, color: subtle),
          ),
        ),
      const SizedBox(height: 16),
      Divider(),
      const SizedBox(height: 16),
      Text('执行成员', style: type(14, weight: FontWeight.w600)),
      const SizedBox(height: 10),
      for (final (role, profile) in [
        if (task.hasTeam()) ...[
          ('资料员', task.team.researcher),
          ('审校', task.team.reviewer),
        ],
        (task.hasTeam() ? '编辑' : '', task.member),
      ]) ...[
        Row(
          children: [
            Avatar(profile.avatar, size: 32),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                profile.name,
                style: type(15),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (role.isNotEmpty) Text(role, style: type(12, color: subtle)),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          profile.instructions,
          style: type(13, color: subtle),
          maxLines: task.hasTeam() ? 3 : 8,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 14),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final displayed = task;
      final recipient = shownRecipient(session.view);
      final wide =
          box.maxWidth >= 900 &&
          MediaQuery.textScalerOf(context).scale(16) <= 20;
      final narrow = box.maxWidth < 550;
      final showCancel = stage != Stage.ACCEPTED && stage != Stage.CANCELLED;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: narrow ? 16 : 32,
                vertical: 24,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 740),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      InferenceQueueList(session, taskId: task.row.id),
                      if (session.view?.capabilities.scopedTools == true)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: ScopedToolAccessButton(
                            client: ScopedToolClient.forTask(
                              session.transport,
                              taskId: task.row.id,
                              revision: task.row.revision,
                            ),
                            onAttachReceipt:
                                widget.workspace == null ||
                                    session
                                            .view
                                            ?.capabilities
                                            .deviceAttachments !=
                                        true
                                ? null
                                : (receipt) => unawaited(
                                    offerAttachmentReceipt(
                                      context,
                                      widget.workspace!,
                                      ScopedToolClient.forTask(
                                        session.transport,
                                        taskId: task.row.id,
                                        revision: task.row.revision,
                                      ),
                                      receipt,
                                    ),
                                  ),
                          ),
                        ),
                      if (!wide)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () =>
                                panel<void>(context, '本机记录', _details()),
                            icon: Icon(LucideIcons.listChecks, size: 17),
                            label: Text('任务详情 · ${phaseLabel(stage)}'),
                          ),
                        ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Container(
                          margin: EdgeInsetsDirectional.only(
                            start: narrow ? 16 : 32,
                          ),
                          padding: const EdgeInsets.symmetric(
                            vertical: 12,
                            horizontal: 16,
                          ),
                          decoration: BoxDecoration(
                            color: tint,
                            borderRadius: BorderRadius.only(
                              topLeft: Radius.circular(14),
                              bottomLeft: Radius.circular(14),
                              bottomRight: Radius.circular(14),
                              topRight: Radius.circular(4),
                            ),
                          ),
                          child: SelectableText(
                            task.row.goal,
                            style: type(16, color: forest, height: 1.6),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          if (task.hasTeam())
                            TeamPortrait(task.team, size: 36)
                          else
                            Avatar(task.member.avatar, size: 36),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              task.hasTeam()
                                  ? task.team.name
                                  : task.member.name,
                              style: type(16, weight: FontWeight.w600),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (showCancel)
                            TextButton.icon(
                              onPressed: enabled ? cancel : null,
                              icon: Icon(LucideIcons.ban, size: 15),
                              label: const Text('取消任务'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (!session.ready &&
                          session.supportsModels &&
                          showCancel)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () => modelSettings(context, session),
                            child: const Text('模型未就绪，打开设置'),
                          ),
                        ),
                      if (stage == Stage.REVIEW && task.error.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            task.error,
                            style: type(14, color: amber),
                          ),
                        ),
                      if (task.instruction.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Text(
                            '修改要求 · ${task.instruction}',
                            style: type(14, color: subtle),
                          ),
                        ),
                      if (task.hasInteraction() &&
                          task.interaction.hasResponse())
                        AgentReceipt(
                          surface: task.interaction.surface,
                          event: task.interaction.response,
                        ),
                      if (stage != Stage.REVIEW && stage != Stage.ACCEPTED) ...[
                        _status(recipient),
                        const SizedBox(height: 22),
                      ],
                      if (task.drafts.isNotEmpty) _result(),
                      if ((stage == Stage.ACCEPTED ||
                              stage == Stage.CANCELLED) &&
                          chosen == null &&
                          session.view?.session.canContinue == true) ...[
                        if (session.view?.apiDefault == true)
                          RecipientNote(session.view),
                        NextTurn(
                          key: ValueKey(task.row.id),
                          cancelled: stage == Stage.CANCELLED,
                          onSubmit:
                              session.ready &&
                                  !session.working &&
                                  (recipient != null ||
                                      session.view?.apiDefault != true) &&
                                  !session.sending
                              ? (text, ask) => session.submit(
                                  Operation.START,
                                  target: displayed,
                                  text: text,
                                  requestInput: ask,
                                  expectedRecipient: recipient?.binding,
                                )
                              : null,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (wide)
            Container(
              width: 292,
              decoration: BoxDecoration(
                color: paper,
                border: Border(left: BorderSide(color: line)),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: _details(),
              ),
            ),
        ],
      );
    },
  );
}
