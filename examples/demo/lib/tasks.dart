import 'package:flutter/material.dart' hide Action;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_demo/onagents_demo.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'dialogs.dart';
import 'session.dart';

class TaskBadge extends StatelessWidget {
  const TaskBadge(this.task, {super.key});
  final Task task;
  @override
  Widget build(BuildContext context) {
    final (fg, bg) = switch (task.phase) {
      Phase.ACCEPTED => (teal, const Color(0xffe3f2e8)),
      Phase.REQUESTED ||
      Phase.DECLINED ||
      Phase.PAUSED => (amber, const Color(0xffffefd9)),
      Phase.CANCELLED => (subtle, surface),
      _ => (forest, tint),
    };
    return Label(task.label, fg: fg, bg: bg, dot: true);
  }
}

class ApprovalCard extends StatefulWidget {
  const ApprovalCard(this.room, {super.key});
  final Room room;
  @override
  State<ApprovalCard> createState() => _ApprovalCardState();
}

class _ApprovalCardState extends State<ApprovalCard> {
  bool expanded = false;

  void toggleSources() {
    setState(() => expanded = !expanded);
    if (!expanded) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !expanded) return;
      final position = Scrollable.of(context).position;
      final box = context.findRenderObject()! as RenderBox;
      final duration = MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200);
      // The request ends the timeline. Keep all choices in view when they
      // fit, otherwise start at the first file instead of skipping the list.
      if (box.size.height > position.viewportDimension) {
        Scrollable.ensureVisible(
          context,
          duration: duration,
          curve: Curves.easeOut,
        );
      } else if (duration == Duration.zero) {
        position.jumpTo(position.maxScrollExtent);
      } else {
        position.animateTo(
          position.maxScrollExtent,
          duration: duration,
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final task = room.current!;
    final short = MediaQuery.sizeOf(context).height < 500;
    return Consumer(
      builder: (ctx, ref, _) {
        final session = ref.watch(sessionProvider);
        final allowed = session.selections.putIfAbsent(
          task.id,
          () => {for (var i = 1; i <= sources.length; i++) i},
        );
        final enabled = session.ready;
        final denied = task.phase == Phase.DECLINED;
        final names = room.spec.members
            .map((id) => session.workspace!.member(id).name)
            .join('、');
        return Container(
          constraints: const BoxConstraints(maxWidth: 504),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xffdde5df)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0e193529),
                blurRadius: 22,
                offset: Offset(0, 5),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(18, short ? 10 : 18, 18, 0),
                child: Row(
                  children: [
                    Icon(LucideIcons.shieldCheck, color: accent, size: 21),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        denied ? '未获读取许可' : '资料读取申请',
                        style: type(16, weight: FontWeight.bold),
                      ),
                    ),
                    Label('只读'),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  18,
                  short ? 8 : 15,
                  18,
                  short ? 8 : 16,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (denied)
                      Text(
                        '没有读取任何资料。可以重新选择范围，或提交标记证据缺口的草稿。',
                        style: type(14, color: body, height: 1.65),
                      )
                    else ...[
                      Semantics(
                        button: true,
                        container: true,
                        expanded: expanded,
                        child: Material(
                          color: const Color(0xfff6f7f3),
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            onTap: toggleSources,
                            borderRadius: BorderRadius.circular(10),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  const FolderArt(),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '项目周记',
                                          style: type(
                                            14,
                                            weight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          '小林的笔记本 · 已选 ${allowed.length}/${sources.length} 份',
                                          style: type(12, color: subtle),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    expanded ? '收起' : '调整范围',
                                    style: type(
                                      12,
                                      color: forest,
                                      weight: FontWeight.w500,
                                    ),
                                  ),
                                  Icon(
                                    expanded
                                        ? LucideIcons.chevronUp
                                        : LucideIcons.chevronDown,
                                    color: accent,
                                    size: 18,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (expanded) ...[
                        const SizedBox(height: 6),
                        Material(
                          type: MaterialType.transparency,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var i = 1; i <= sources.length; i++)
                                CheckboxListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  controlAffinity:
                                      ListTileControlAffinity.leading,
                                  title: Text(
                                    sources[i - 1].name,
                                    style: type(13),
                                  ),
                                  value: allowed.contains(i),
                                  onChanged: !enabled
                                      ? null
                                      : (checked) => setState(() {
                                          if (checked == true) {
                                            allowed.add(i);
                                          } else {
                                            allowed.remove(i);
                                          }
                                        }),
                                ),
                            ],
                          ),
                        ),
                        Text(
                          '任务：${task.goal}\n每份最多分享 200 字摘要和 80 字引用，可能包含敏感事实。原件留在资料端。',
                          style: type(12, color: subtle, height: 1.65),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Text(
                        '本次任务仅向$names共享摘要和引用。',
                        style: type(13, color: subtle, height: 1.65),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 6,
                      alignment: WrapAlignment.end,
                      children: [
                        OutlinedButton(
                          onPressed: !enabled
                              ? null
                              : () => session.submit(
                                  denied ? Action.WITHOUT_SOURCES : Action.DENY,
                                  room: room,
                                ),
                          child: Text(denied ? '带缺口提交' : '拒绝'),
                        ),
                        FilledButton.icon(
                          onPressed: !enabled || (!denied && allowed.isEmpty)
                              ? null
                              : () => session.submit(
                                  denied ? Action.REOPEN : Action.APPROVE,
                                  room: room,
                                  files: denied ? null : allowed,
                                ),
                          icon: Icon(
                            denied ? LucideIcons.rotateCcw : LucideIcons.check,
                            size: 17,
                          ),
                          label: Text(denied ? '重新申请' : '允许本次'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

Future<void> openReport(
  BuildContext context,
  Room room,
  Task task, {
  int? version,
}) => panel(
  context,
  '项目周报',
  ReportViewer(room.spec.id, task.id, version ?? task.reports.length),
  width: 580,
  scrollBody: false,
);

class ReportViewer extends ConsumerStatefulWidget {
  const ReportViewer(this.roomId, this.taskId, this.version, {super.key});
  final String roomId, taskId;
  final int version;
  @override
  ConsumerState<ReportViewer> createState() => _ReportViewerState();
}

class _ReportViewerState extends ConsumerState<ReportViewer> {
  late int version = widget.version;
  bool compare = false, editing = false;
  String request = '按风险影响排序，先列出风险';
  final _formKey = GlobalKey();

  void toggleEditor() {
    setState(() => editing = !editing);
    if (!editing) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _formKey.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          alignment: 1,
          duration: MediaQuery.disableAnimationsOf(target)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final room = session.workspace?.findRoom(widget.roomId);
    final task = room?.tasks.where((t) => t.id == widget.taskId).firstOrNull;
    if (room == null || task == null || task.reports.length < version) {
      return const Text('版本已失效，请重新打开。');
    }
    final report = task.reports[version - 1];
    final latest = task.reports.length == version;
    final canEdit = latest && task.phase == Phase.REVIEW && session.ready;
    final short = MediaQuery.sizeOf(context).height < 520;
    final inlineStatus = short && task.reports.length == 1;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!inlineStatus) ...[
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final r in task.reports)
                ChoiceChip(
                  label: Text('v${r.version}'),
                  selected: version == r.version,
                  showCheckmark: false,
                  onSelected: (_) => setState(() {
                    version = r.version;
                    editing = false;
                    compare = false;
                  }),
                ),
              if (version > 1)
                FilterChip(
                  selected: compare,
                  label: const Text('与上版对比'),
                  onSelected: (v) => setState(() => compare = v),
                ),
              if (latest)
                TaskBadge(task)
              else
                Label('历史版本', fg: subtle, bg: surface),
            ],
          ),
          SizedBox(height: short ? 8 : 16),
        ],
        if (!latest)
          Text(
            '已有新版本 v${task.reports.length}，请切换后验收。',
            style: type(13, color: amber),
          ),
        if (report.request.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '修改意见 · ${report.request}',
              style: type(13, color: forest),
            ),
          ),
        if (compare && version > 1) ...[
          _ReportBody(task.reports[version - 2], previous: true),
          const SizedBox(height: 12),
          Text(
            '本次调整',
            style: type(13, color: teal, weight: FontWeight.w600),
          ),
        ],
        _ReportBody(report, status: inlineStatus ? TaskBadge(task) : null),
        const SizedBox(height: 14),
        if (task.sources.isNotEmpty) ...[
          Text('资料出处 · 已共享片段', style: type(14, weight: FontWeight.w600)),
          for (final id in task.sources)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(
                '[$id] ${sources[id - 1].name}',
                style: type(13, color: forest),
              ),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    sources[id - 1].quote,
                    style: type(13, color: body),
                  ),
                ),
              ],
            ),
        ] else
          Text('本版没有获准引用的资料。', style: type(13, color: amber)),
        if (!session.online)
          Text('离线副本，仅供查看。重连后请重新核对版本。', style: type(13, color: amber)),
        if (latest && task.phase == Phase.REVIEW && editing) ...[
          const SizedBox(height: 16),
          FormBlock(
            '修改意见',
            TextFormField(
              initialValue: request,
              maxLength: 180,
              maxLines: 2,
              onChanged: (v) => setState(() => request = v),
              decoration: const InputDecoration(hintText: '例如：精简文字'),
            ),
          ),
          Text(
            '模拟修订支持「风险优先」和「精简」。',
            key: _formKey,
            style: type(12, color: subtle),
          ),
        ],
      ],
    );
    final controls = Wrap(
      spacing: 10,
      runSpacing: 6,
      alignment: WrapAlignment.end,
      children: [
        OutlinedButton(
          onPressed: !canEdit ? null : toggleEditor,
          child: Text(editing ? '返回' : '要求修改'),
        ),
        FilledButton(
          onPressed: !canEdit || (editing && request.trim().isEmpty)
              ? null
              : () {
                  if (session.submit(
                    editing ? Action.REVISE : Action.ACCEPT,
                    room: room,
                    expected: task,
                    version: version,
                    text: editing ? request : null,
                  )) {
                    Navigator.pop(context);
                  }
                },
          child: Text(editing ? '提交修改' : '验收此版'),
        ),
      ],
    );
    // Keep actions reachable on a phone. If the keyboard or large type
    // leaves very little height, let the actions scroll with the content.
    return LayoutBuilder(
      builder: (ctx, box) {
        final showActions = latest && task.phase == Phase.REVIEW;
        final pinned =
            showActions &&
            box.maxHeight >= 230 &&
            MediaQuery.textScalerOf(ctx).scale(14) < 24;
        final scroll = SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(22, short ? 10 : 16, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              content,
              if (showActions && !pinned) ...[
                const SizedBox(height: 14),
                controls,
              ],
            ],
          ),
        );
        if (!pinned) return scroll;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(child: scroll),
            const Divider(),
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 22,
                vertical: short ? 6 : 14,
              ),
              child: controls,
            ),
          ],
        );
      },
    );
  }
}

class _ReportBody extends StatelessWidget {
  const _ReportBody(this.report, {this.previous = false, this.status});
  final Report report;
  final bool previous;
  final Widget? status;

  @override
  Widget build(BuildContext context) {
    final summary = ('本周进展', report.summary), risks = ('风险与行动', report.risks);
    final short = MediaQuery.sizeOf(context).height < 520;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: previous ? surface : const Color(0xfff0f6f0),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!previous && !short) ...[
            LayoutBuilder(
              builder: (_, box) => Landscape(
                height: (box.maxWidth / 2.95).clamp(78.0, 172.0),
                radius: 10,
              ),
            ),
            const SizedBox(height: 16),
          ],
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (short && !previous)
                const SizedBox(
                  width: 52,
                  child: Landscape(height: 30, radius: 6),
                ),
              Text(
                '项目周报 v${report.version}',
                style: type(16, weight: FontWeight.bold),
              ),
              ?status,
            ],
          ),
          for (final section
              in report.riskFirst ? [risks, summary] : [summary, risks]) ...[
            SizedBox(height: short ? 8 : 14),
            Text(section.$1, style: type(14, weight: FontWeight.w600)),
            const SizedBox(height: 4),
            SelectableText(
              section.$2,
              style: type(14, color: body, height: 1.7),
            ),
          ],
        ],
      ),
    );
  }
}

class TaskPane extends ConsumerWidget {
  const TaskPane(this.roomId, {super.key, this.onClose});
  final String roomId;
  final VoidCallback? onClose;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final ws = session.workspace!;
    final room = ws.findRoom(roomId);
    if (room == null) return const SizedBox.shrink();
    final task = room.current;
    final lead = ws.member(room.spec.lead);
    final people = room.spec.members.map(ws.member).toList();
    final approved = task != null && task.sources.isNotEmpty;
    final review = task?.phase == Phase.REVIEW;
    final done = task?.phase == Phase.ACCEPTED;
    final phase = task?.phase;
    final paused = phase == Phase.PAUSED;
    final canceled = phase == Phase.CANCELLED;
    final noSources = task != null && task.reports.isNotEmpty && !approved;
    final current = task == null
        ? 0
        : done
        ? 4
        : task.reports.isNotEmpty
        ? 3
        : task.step > 0
        ? 2
        : 1;
    final steps = [
      ('明确任务目标', lead.name),
      (
        noSources
            ? '跳过资料读取'
            : approved
            ? '收集项目资料'
            : '申请读取周记',
        task == null ? '' : ws.member(task.reader).name,
      ),
      (
        noSources ? '标注资料缺口' : '核实进展与风险',
        task == null ? '' : ws.member(task.reviewer).name,
      ),
      ('整理草稿并验收', lead.name),
    ];
    return ColoredBox(
      color: paper,
      child: Column(
        children: [
          SizedBox(
            height: 80,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 14, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '任务详情',
                      style: type(18, weight: FontWeight.bold),
                    ),
                  ),
                  if (onClose != null)
                    IconButton(
                      onPressed: onClose,
                      tooltip: '收起详情',
                      icon: const Icon(LucideIcons.x, size: 19),
                    ),
                ],
              ),
            ),
          ),
          const Divider(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 22),
              children: [
                if (task != null) ...[
                  const Landscape(height: 108),
                  const SizedBox(height: 17),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '项目周报',
                          style: type(18, weight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(width: 5),
                      TaskBadge(task),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    task.goal,
                    style: type(13.5, color: subtle, height: 1.7),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '协作进度',
                          style: type(14, weight: FontWeight.w600),
                        ),
                      ),
                      Text(
                        '$current / 4',
                        style: type(12, color: subtle, weight: FontWeight.w500),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  for (var i = 0; i < steps.length; i++)
                    _StepRow(
                      steps[i].$1,
                      steps[i].$2,
                      complete: i < current,
                      active: i == current && !canceled,
                      last: i == steps.length - 1,
                    ),
                  if (review || done) ...[
                    const SizedBox(height: 4),
                    FilledButton.icon(
                      onPressed: () => openReport(context, room, task),
                      icon: const Icon(LucideIcons.fileText, size: 18),
                      label: Text('查看周报 v${task.reports.length}'),
                    ),
                  ],
                  if (room.active) ...[
                    if (paused || phase == Phase.RUNNING)
                      OutlinedButton.icon(
                        onPressed: session.ready
                            ? () => session.submit(
                                paused ? Action.RESUME : Action.PAUSE,
                                room: room,
                              )
                            : null,
                        icon: Icon(
                          paused ? LucideIcons.play : LucideIcons.pause,
                          size: 16,
                        ),
                        label: Text(paused ? '恢复任务' : '暂停任务'),
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: subtle,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                        ),
                        onPressed: !session.ready
                            ? null
                            : () async {
                                if (await confirm(
                                      context,
                                      '取消当前任务？',
                                      '成员将停止后续工作，已共享的资料和历史版本仍会保留。',
                                      '确认取消',
                                    ) &&
                                    context.mounted) {
                                  final fresh = session.workspace!.findRoom(
                                    roomId,
                                  );
                                  if (fresh?.current?.id == task.id) {
                                    session.submit(Action.CANCEL, room: fresh);
                                  }
                                }
                              },
                        icon: const Icon(LucideIcons.ban, size: 17),
                        label: const Text('取消任务'),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  const Divider(),
                  const SizedBox(height: 20),
                ] else ...[
                  Text('暂无进行中的任务', style: type(14, color: subtle)),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: session.ready
                        ? () => startTask(context, session, room)
                        : null,
                    icon: const Icon(Icons.add),
                    label: const Text('发起任务'),
                  ),
                  const SizedBox(height: 24),
                  const Divider(),
                  const SizedBox(height: 24),
                ],
                Text(
                  '参与成员 · ${people.length}',
                  style: type(14, weight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                for (final a in people)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Avatar(a.style, size: 33),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            a.name,
                            style: type(14, weight: FontWeight.w600),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 100),
                          child: Text(
                            a.role,
                            style: type(13, color: subtle),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        if (a.id == lead.id)
                          Tooltip(
                            message: '负责人',
                            child: Icon(
                              LucideIcons.crown,
                              size: 15,
                              color: amber,
                            ),
                          ),
                      ],
                    ),
                  ),
                if (room.tasks.length > 1) ...[
                  const SizedBox(height: 16),
                  const Divider(),
                  const SizedBox(height: 16),
                  Text('历史成果', style: type(14, weight: FontWeight.w600)),
                  for (final t in room.tasks.reversed.skip(1))
                    if (t.reports.isNotEmpty)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          t.goal,
                          style: type(13),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${t.label} · v${t.reports.length}',
                          style: type(12, color: subtle),
                        ),
                        onTap: () => openReport(context, room, t),
                      ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow(
    this.title,
    this.name, {
    required this.complete,
    required this.active,
    required this.last,
  });
  final String title, name;
  final bool complete, active, last;
  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 22,
          child: Column(
            children: [
              SizedBox(
                height: 22,
                child: Center(
                  child: complete
                      ? Icon(Icons.check_circle_rounded, color: teal, size: 20)
                      : Container(
                          alignment: Alignment.center,
                          width: active ? 17 : 14,
                          height: active ? 17 : 14,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: active ? accent : const Color(0xffc9d2cb),
                              width: active ? 2 : 1.5,
                            ),
                          ),
                          child: active ? Dot(accent, size: 7) : null,
                        ),
                ),
              ),
              if (!last)
                Expanded(
                  child: Container(
                    width: 1.4,
                    color: complete ? const Color(0xffa5cbba) : line,
                    margin: const EdgeInsets.symmetric(vertical: 2),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(bottom: last ? 10 : 19),
            child: Text(
              title,
              style: type(
                14,
                color: active
                    ? forest
                    : complete
                    ? ink
                    : subtle,
                weight: active ? FontWeight.bold : FontWeight.w500,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 67),
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: type(12.5, color: subtle, height: 1.65),
          ),
        ),
      ],
    ),
  );
}
