import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_chat/onagents_chat.dart' show AgentReply;
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'time_label.dart';
import 'agent_editor.dart' show agentToolModeLabel, effectiveToolMode;
import 'quick_model_picker.dart';
import 'inference_controls.dart' show limitsFor;
import 'controller.dart';
import 'pane_layout.dart';
import 'devices.dart';
import 'goal_panel.dart';
import 'goal_result.dart';
import 'group_activity.dart';
import 'private_facts.dart';
import 'shared_note.dart';
import 'resume_conflict.dart';

class ThreadPane extends StatefulWidget {
  const ThreadPane({super.key, required this.state, required this.models});
  final WorkspaceController state;
  final VoidCallback models;

  @override
  State<ThreadPane> createState() => _ThreadPaneState();
}

class _ThreadPaneState extends State<ThreadPane> with WidgetsBindingObserver {
  WorkspaceController get state => widget.state;
  late final draft = TextEditingController(text: state.draft);
  final focus = FocusNode();
  final scroll = ScrollController(keepScrollOffset: false);
  String target = '';
  int last = 0;
  ChatState? lastState;
  String partial = '';
  final awayFromEnd = ValueNotifier(false);
  bool _checkScheduled = false;
  bool _routeVisible = false;
  int _followRequest = 0;
  final _viewportKey = GlobalKey();
  final _rowKeys = <int, GlobalKey>{};
  int? _restored, _submitted;
  bool _userScrolled = false;
  bool _restoringPosition = false;
  Timer? _savePosition;

  bool _scrollEvent(ScrollNotification e) {
    if (e.depth != 0 || !state.book.hasChatResume()) return false;
    if (e is ScrollUpdateNotification && e.dragDetails != null ||
        e is UserScrollNotification && e.direction != ScrollDirection.idle) {
      _userScrolled = true;
      _followRequest++;
      _restored = state.book.chatResume.hasAnchor()
          ? state.book.chatResume.anchor
          : null;
    }
    if (e is ScrollEndNotification && _userScrolled) {
      _userScrolled = false;
      _savePosition?.cancel();
      _savePosition = Timer(
        const Duration(milliseconds: 200),
        _rememberPosition,
      );
    }
    return false;
  }

  void _rememberPosition() {
    if (!mounted || !_routeVisible || !scroll.hasClients) return;
    final viewport = _viewportKey.currentContext?.findRenderObject();
    if (viewport is! RenderBox || !viewport.hasSize) return;
    int? anchor;
    if (scroll.position.extentAfter <= 2) {
      anchor = 0;
    } else {
      final rows = [...state.older, ...state.book.messages];
      for (final m in rows) {
        final box = _rowKeys[m.sequence]?.currentContext?.findRenderObject();
        if (box is! RenderBox || !box.hasSize || m.state != ChatState.POSTED) {
          continue;
        }
        final y = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
        if (y + box.size.height > 1 && y < viewport.size.height) {
          anchor = m.sequence;
          break;
        }
      }
    }
    if (anchor != null && anchor != _submitted) {
      _submitted = anchor;
      unawaited(state.recordPosition(state.selected, anchor));
    }
  }

  Future<void> _restoreAnchor(int seq) async {
    final thread = state.selected;
    if (seq == 0) {
      _bottom(force: true);
      return;
    }
    final request = ++_followRequest;
    bool active() =>
        mounted && state.selected == thread && request == _followRequest;
    while (active() &&
        state.hasMore &&
        !state.loadingMore &&
        state.ready &&
        (state.older.firstOrNull ?? state.book.messages.firstOrNull)
                ?.sequence !=
            null &&
        (state.older.firstOrNull ?? state.book.messages.first).sequence > seq) {
      final previous = state.older.length;
      await state.earlier();
      if (state.older.length == previous) break;
    }
    if (!active() || !scroll.hasClients) return;
    final rows = [...state.older, ...state.book.messages];
    final index = rows.indexWhere((m) => m.sequence == seq);
    if (index < 0) return;
    var low = 0.0, high = scroll.position.maxScrollExtent;
    for (var i = 0; i < 15 && active(); i++) {
      final visible = _rowKeys[seq]?.currentContext;
      if (visible != null && visible.mounted) {
        await Scrollable.ensureVisible(visible, alignment: 0);
        return;
      }
      final offset = i == 0
          ? high * index / (rows.length > 1 ? rows.length - 1 : 1)
          : (low + high) / 2;
      scroll.jumpTo(offset.clamp(0, scroll.position.maxScrollExtent));
      await WidgetsBinding.instance.endOfFrame;
      if (!active()) return;
      final built = rows
          .where((r) => _rowKeys[r.sequence]?.currentContext != null)
          .toList();
      if (built.isEmpty) return;
      if (seq < built.first.sequence) {
        high = offset;
      } else {
        low = offset.clamp(0, scroll.position.maxScrollExtent);
        high = high.clamp(low, scroll.position.maxScrollExtent);
      }
    }
  }

  Size? _viewport;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    scroll.addListener(_checkReadPosition);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkReadPosition();
  }

  void _checkReadPosition() {
    if (!mounted ||
        _checkScheduled ||
        _restoringPosition ||
        state.group == null) {
      return;
    }
    _checkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      if (!mounted ||
          !scroll.hasClients ||
          !scroll.position.hasContentDimensions) {
        return;
      }
      final position = scroll.position;
      awayFromEnd.value = position.extentAfter > 2;
      final activity = WidgetsBinding.instance.lifecycleState;
      if (_restoringPosition ||
          !_routeVisible ||
          (activity != null && activity != AppLifecycleState.resumed) ||
          Scaffold.maybeOf(context)?.isDrawerOpen == true ||
          position.viewportDimension <= 0 ||
          awayFromEnd.value ||
          state.loadingMore ||
          state.group == null) {
        return;
      }
      final row = state.book.messages.lastOrNull;
      if (row == null ||
          row.sequence != last ||
          row.state == ChatState.GENERATING ||
          row.state == ChatState.PUBLISHING ||
          row.state == ChatState.REMOTE_PENDING) {
        return;
      }
      unawaited(state.confirmVisible(state.book.thread, row.sequence));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _savePosition?.cancel();
    awayFromEnd.dispose();
    draft.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _draftChanged(String text) {
    if (text != state.draft && !state.saving) state.editDraft(text);
    setState(() {});
  }

  bool get _draftConflict =>
      state.book.chatResume.conflicts.any((c) => c.kind == 'draft');

  bool get _canOpenGoal =>
      state.canStartGoal &&
      state.book.thread == state.selected &&
      draft.text == state.draft &&
      !_draftConflict;

  Future<void> _submitGoal() async {
    if (!_canOpenGoal) return;
    final controller = state;
    final thread = controller.selected;
    final revision = controller.goalRevision;
    final previous = controller.goal?.id;
    final original = draft.text;
    final submitted = await editGoal(
      context,
      controller,
      initialObjective: original,
    );
    // A prepared review also closes the editor successfully. Only clear
    // the draft acknowledged as a new goal in the original thread.
    if (!mounted ||
        !submitted ||
        original.trim().isEmpty ||
        controller != state ||
        state.selected != thread ||
        state.book.thread != thread ||
        state.goalRevision != revision ||
        state.review != null ||
        state.goal?.id == previous ||
        state.goal?.objective != original.trim() ||
        _draftConflict ||
        draft.text != original ||
        state.draft != original) {
      return;
    }
    state.editDraft('');
    setState(draft.clear);
  }

  Future<void> _send() async {
    final text = draft.text.trim();
    if (text.isEmpty || !_canSend) return;
    final sent = await state.send(text, target: target);
    if (!mounted || !sent) return;
    setState(draft.clear);
    focus.requestFocus();
    _bottom(force: true);
  }

  bool get _inference =>
      !state.isRemote &&
      !state.isGroupGuest &&
      (state.agent != null ||
          (target.isNotEmpty && !target.startsWith('remote/')));

  bool get _canSend {
    if (!state.ready ||
        state.generating ||
        state.goalActive ||
        _draftConflict) {
      return false;
    }
    if (state.isRemote) return state.remoteQueueable;
    if (state.group != null &&
        (!state.canPostGroup ||
            (target.isNotEmpty && !state.canAddressMember(target)))) {
      return false;
    }
    return !_inference ||
        (state.book.pending == 0 &&
            state.session.supportsInference &&
            !state.session.working &&
            state.agentReady(_assigned));
  }

  ChatAgent? get _assigned => state.agent ?? state.findAgent(target);

  void _bottom({bool force = false}) {
    final threshold = state.group == null ? 70 : 2;
    if (!force &&
        scroll.hasClients &&
        scroll.position.extentAfter > threshold) {
      return;
    }
    // A lazy list initially estimates its extent. A newly laid out,
    // wrapped reply can change the true end after the first jump.
    final request = ++_followRequest;
    var remaining = 6;
    void follow(Duration _) {
      if (!mounted || request != _followRequest || !scroll.hasClients) return;
      final position = scroll.position;
      if (position.isScrollingNotifier.value ||
          !position.hasContentDimensions) {
        return;
      }
      if (position.extentAfter > 2 && remaining-- > 0) {
        scroll.jumpTo(position.maxScrollExtent);
        WidgetsBinding.instance.addPostFrameCallback(follow);
        WidgetsBinding.instance.ensureVisualUpdate();
      } else {
        _checkReadPosition();
      }
    }

    WidgetsBinding.instance.addPostFrameCallback(follow);
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Widget _followResize(Widget child) => LayoutBuilder(
    builder: (_, limits) {
      final previous = _viewport;
      _viewport = limits.biggest;
      // Inspect the *old* scroll position before the list reflows for a
      // sidebar, a keyboard, or a goal banner. Leave history readers alone.
      if (previous != null &&
          previous != _viewport &&
          state.group != null &&
          !state.loadingMore &&
          scroll.hasClients &&
          scroll.position.hasContentDimensions) {
        _bottom();
      }
      return child;
    },
  );

  Future<void> _earlier() async {
    _followRequest++;
    final previous = scroll.position.maxScrollExtent;
    final at = scroll.offset;
    await state.earlier();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      final max = scroll.position.maxScrollExtent;
      scroll.jumpTo((at + max - previous).clamp(0, max));
    });
  }

  @override
  Widget build(BuildContext context) {
    _routeVisible =
        (ModalRoute.isCurrentOf(context) ?? true) &&
        TickerMode.valuesOf(context).enabled;
    final rows = [...state.older, ...state.book.messages];
    final current = rows.lastOrNull?.sequence ?? 0;
    // A remote placeholder can become a wrapped reply without changing
    // sequence or streaming partials. Preserve the reader's position.
    final tailState = rows.lastOrNull?.state;
    if (current != last ||
        partial != state.book.partial ||
        tailState != lastState) {
      lastState = tailState;
      final restoreOnEntry =
          last == 0 &&
          state.book.chatResume.hasAnchor() &&
          state.book.chatResume.anchor > 0;
      if (!restoreOnEntry) _bottom(force: last == 0);
      last = current;
      partial = state.book.partial;
    }
    if (state.book.hasChatResume()) {
      final value = state.draft;
      if (draft.text != value && draft.value.composing.isCollapsed) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && state.draft == value && draft.text != value) {
            setState(() {
              draft.value = TextEditingValue(
                text: value,
                selection: TextSelection.collapsed(offset: value.length),
              );
            });
          }
        });
      }
      final resume = state.book.chatResume;
      if (rows.isNotEmpty &&
          state.book.thread == state.selected &&
          resume.hasAnchor() &&
          _restored != resume.anchor &&
          !_userScrolled) {
        _restored = resume.anchor;
        if (_submitted != resume.anchor) {
          _restoringPosition = true;
          WidgetsBinding.instance.addPostFrameCallback((_) async {
            if (!mounted) return;
            try {
              await _restoreAnchor(resume.anchor);
            } finally {
              _restoringPosition = false;
              if (mounted) _checkReadPosition();
            }
          });
        }
      }
    }
    _checkReadPosition();
    if (state.group != null && !state.group!.agentIds.contains(target)) {
      target = '';
    }
    return ColoredBox(
      color: paper,
      child: LayoutBuilder(
        builder: (context, limits) {
          final compact = limits.maxWidth < 495;
          final tight = limits.maxHeight < 370;
          final padding = compact ? 16.0 : 24.0;
          return Column(
            children: [
              if (state.goal != null || state.review != null)
                GoalProgress(state: state, compact: compact || tight),
              if (state.book.chatResume.conflicts.isNotEmpty)
                ResumeConflicts(state),
              Expanded(
                child: rows.isEmpty
                    ? _empty()
                    : Stack(
                        fit: StackFit.expand,
                        children: [
                          _followResize(
                            NotificationListener<ScrollMetricsNotification>(
                              onNotification: (notification) {
                                if (notification.depth == 0) {
                                  _checkReadPosition();
                                }
                                return false;
                              },
                              child: NotificationListener<ScrollNotification>(
                                onNotification: _scrollEvent,
                                child: ListView.builder(
                                  key: _viewportKey,
                                  controller: scroll,
                                  padding: EdgeInsets.fromLTRB(
                                    padding,
                                    16,
                                    padding,
                                    16,
                                  ),
                                  itemCount: rows.length + 1,
                                  itemBuilder: (context, i) {
                                    if (i == 0) {
                                      return state.hasMore
                                          ? Center(
                                              child: TextButton(
                                                onPressed: state.loadingMore
                                                    ? null
                                                    : _earlier,
                                                child: Text(
                                                  state.loadingMore
                                                      ? '正在读取'
                                                      : '查看更早的消息',
                                                ),
                                              ),
                                            )
                                          : const SizedBox.shrink();
                                    }
                                    final message = rows[i - 1];
                                    final time =
                                        DateTime.fromMillisecondsSinceEpoch(
                                          message.created * 1000,
                                        );
                                    final showDate =
                                        i == 1 ||
                                        !DateUtils.isSameDay(
                                          time,
                                          DateTime.fromMillisecondsSinceEpoch(
                                            rows[i - 2].created * 1000,
                                          ),
                                        );
                                    return Center(
                                      key: _rowKeys.putIfAbsent(
                                        message.sequence,
                                        GlobalKey.new,
                                      ),
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: threadMeasure,
                                        ),
                                        child: Column(
                                          children: [
                                            if (showDate)
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                  bottom: 12,
                                                ),
                                                child: _day(time),
                                              ),
                                            _message(message, compact),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                          if (state.group != null &&
                              (state.book.unread[state.selected] ?? 0) > 0)
                            Positioned(
                              bottom: 10,
                              left: 10,
                              right: 10,
                              child: ValueListenableBuilder<bool>(
                                valueListenable: awayFromEnd,
                                builder: (_, away, _) => !away
                                    ? const SizedBox.shrink()
                                    : Center(
                                        child: FilledButton.icon(
                                          icon: Icon(
                                            LucideIcons.arrowDown,
                                            size: 16,
                                          ),
                                          label: Text(
                                            state.prefs.hideBadges
                                                ? '回到最新消息'
                                                : '${state.book.unread[state.selected]} 条新消息',
                                          ),
                                          onPressed: () => _bottom(force: true),
                                        ),
                                      ),
                              ),
                            ),
                        ],
                      ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: limits.maxHeight * .68),
                child: SingleChildScrollView(
                  primary: false,
                  padding: EdgeInsets.fromLTRB(
                    padding,
                    4,
                    padding,
                    tight
                        ? 6
                        : compact
                        ? 12
                        : 16,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: threadMeasure),
                    child: LayoutBuilder(
                      builder: (_, bounds) => state.book.hasToolApproval()
                          ? _approval(state.book.toolApproval)
                          : _composer(bounds.maxWidth, tight),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  bool get _dark => Theme.of(context).brightness == Brightness.dark;

  Widget _day(DateTime time) {
    final rule = SizedBox(width: 36, child: Divider(color: line, height: 1));
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        rule,
        Flexible(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              DateUtils.isSameDay(time, DateTime.now())
                  ? '今天'
                  : '${time.year} 年 ${time.month} 月 ${time.day} 日',
              style: type(12, color: muted),
              textAlign: TextAlign.center,
            ),
          ),
        ),
        rule,
      ],
    );
  }

  Widget _empty() {
    final group = state.group;
    if (state.agent != null || state.isRemote) {
      final name = state.remoteAgent?.name ?? state.agent?.member.name;
      final avatar = state.remoteAgent?.avatar ?? state.agent?.member.avatar;
      final canStart =
          state.ready &&
          !_draftConflict &&
          draft.text.isEmpty &&
          state.book.thread == state.selected &&
          state.draft.isEmpty;
      return LayoutBuilder(
        builder: (context, bounds) {
          final short = bounds.maxHeight < 240;
          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!short && avatar != null) ...[
                    Avatar(avatar, size: bounds.maxWidth < 495 ? 56 : 72),
                    const SizedBox(height: 16),
                    Semantics(
                      header: true,
                      child: Text(
                        '和${name ?? "智能体"}开始对话',
                        textAlign: TextAlign.center,
                        style: type(
                          bounds.maxWidth < 495 ? 20 : 24,
                          weight: FontWeight.w700,
                          height: 1.3,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Text(
                    '暂无消息',
                    key: const ValueKey('empty-direct-thread'),
                    style: type(13, color: muted),
                  ),
                  if (!short && canStart) ...[
                    const SizedBox(height: 24),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final (icon, label, prompt) in const [
                          (
                            LucideIcons.listChecks,
                            '制定计划',
                            '请把下面的目标拆成可执行的步骤，并标注优先级。\n',
                          ),
                          (
                            LucideIcons.fileText,
                            '整理要点',
                            '请从以下内容提取关键结论和待办事项。\n',
                          ),
                          (
                            LucideIcons.lightbulb,
                            '比较方案',
                            '请比较以下方案的优缺点和适用条件。\n',
                          ),
                        ])
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              shape: const StadiumBorder(),
                              side: BorderSide(color: line),
                              backgroundColor: Theme.of(
                                context,
                              ).colorScheme.surface,
                            ),
                            onPressed: () {
                              if (draft.text.isNotEmpty ||
                                  state.saving ||
                                  _draftConflict) {
                                return;
                              }
                              draft.value = TextEditingValue(
                                text: prompt,
                                selection: TextSelection.collapsed(
                                  offset: prompt.length,
                                ),
                              );
                              _draftChanged(prompt);
                              focus.requestFocus();
                            },
                            icon: Icon(icon, color: accent, size: 16),
                            label: Text(label),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      );
    }
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (group != null)
                AvatarStack([
                  for (final id in group.agentIds.take(3))
                    state.findAgent(id)?.member.avatar ?? 0,
                ], size: 52),
              const SizedBox(height: 16),
              Text(
                group?.name ?? '',
                textAlign: TextAlign.center,
                style: type(20, weight: FontWeight.w700),
              ),
              const SizedBox(height: 7),
              Text(
                group?.archived == true
                    ? '此设备已退出群聊，只能查看已有消息。'
                    : '${group?.homeDeviceId.isNotEmpty == true ? '消息会同步到群成员所在的设备。' : '消息保存在本机。'}'
                          '普通发送只记录，@ 指定成员可向其提问。'
                          '${state.isDirectGoalGroup
                              ? '提交目标后，成员会直接交付成果。'
                              : state.supportsGroupGoal
                              ? '提交目标后，负责人会安排团队分工。'
                              : ''}',
                style: type(14, color: subtle, height: 1.7),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openResult(ChatMessage message) async {
    final controller = state;
    final thread = controller.selected;
    final goal = await controller.openResult(message);
    if (!mounted || controller != state || state.selected != thread) return;
    if (goal == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('本机无法打开这版成果，请刷新后重试。')));
      return;
    }
    await showGoalResult(
      context,
      state,
      goal,
      version: message.resultVersion,
      historical: state.goal?.id != goal.id,
    );
  }

  bool get _hasToolMode =>
      !state.isRemote &&
      state.group == null &&
      state.agent?.harnessId.isEmpty == true &&
      state.supportsAgentTools &&
      state.book.supportsToolApproval;

  Widget _toolMode(bool compact) {
    final policy = state.toolPolicy;
    final active = policy?.enabled == false ? null : effectiveToolMode(policy);
    final label = active == null ? '工具已关闭' : agentToolModeLabel(active);
    final thread = state.selected;
    final color = active == AgentToolMode.FULL ? danger : forest;
    return MenuAnchor(
      key: ValueKey('tool-mode-$thread'),
      style: const MenuStyle(alignment: AlignmentDirectional.bottomStart),
      menuChildren: [
        for (final mode in const [
          AgentToolMode.ASK,
          AgentToolMode.AUTO,
          AgentToolMode.FULL,
        ])
          MenuItemButton(
            leadingIcon: Icon(active == mode ? Icons.check : null, size: 16),
            onPressed: !state.ready
                ? null
                : () {
                    if (state.selected != thread ||
                        !_hasToolMode ||
                        state.toolPolicy != policy ||
                        active == mode) {
                      return;
                    }
                    state.saveToolPolicy(
                      mode: mode,
                      enabled: true,
                      allowShell: mode == AgentToolMode.FULL,
                      allowWrite: mode == AgentToolMode.FULL,
                      rootDir: policy?.rootDir ?? '',
                      targetDeviceId: policy?.targetDeviceId ?? '',
                    );
                  },
            child: SizedBox(
              width: 224,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      agentToolModeLabel(mode),
                      style: type(13, weight: FontWeight.w600),
                    ),
                    Text(
                      switch (mode) {
                        AgentToolMode.ASK => '每次调用前询问',
                        AgentToolMode.AUTO =>
                          active == mode &&
                                  (policy?.allowWrite == true ||
                                      policy?.allowShell == true)
                              ? '按已保存的预授权范围执行'
                              : '自动读取，写入和脚本先询问',
                        _ => '允许读取、写入和执行脚本，不再询问',
                      },
                      style: type(
                        12,
                        color: mode == AgentToolMode.FULL ? danger : subtle,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
      builder: (_, menu, _) => Tooltip(
        message: '执行授权级别',
        child: TextButton(
          key: const ValueKey('chat-tool-mode'),
          style: TextButton.styleFrom(
            foregroundColor: color,
            minimumSize: const Size(36, 36),
            padding: EdgeInsets.symmetric(horizontal: compact ? 3 : 9),
          ),
          onPressed: !state.ready
              ? null
              : menu.isOpen
              ? menu.close
              : () => menu.open(),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!compact) ...[
                const Icon(LucideIcons.shieldCheck, size: 15),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type(13, weight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 3),
              const Icon(LucideIcons.chevronDown, size: 14),
            ],
          ),
        ),
      ),
    );
  }

  bool get _hasModelPicker =>
      !state.isRemote &&
      state.group == null &&
      state.agent?.harnessId.isEmpty == true &&
      state.session.supportsModels;

  Widget _modelButton(bool compact) {
    final model =
        limitsFor(state.book.modelOptions, state.agent!.backend)?.name ?? '';
    final title = model.isEmpty ? '切换模型' : model;
    return QuickModelSelect(
      state,
      widget.models,
      builder: (select) => Tooltip(
        message: '切换模型',
        child: TextButton(
          key: const ValueKey('chat-model-picker'),
          style: TextButton.styleFrom(
            foregroundColor: forest,
            minimumSize: const Size(36, 36),
            padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 9),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
            ),
          ),
          onPressed: select,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!compact) ...[
                const Icon(LucideIcons.cpu, size: 15),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type(13, weight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 3),
              const Icon(LucideIcons.chevronDown, size: 14),
            ],
          ),
        ),
      ),
    );
  }

  Widget _message(ChatMessage m, bool compact) {
    final me = m.author.isEmpty;
    final working = m.state == ChatState.GENERATING;
    final remotePending = m.state == ChatState.REMOTE_PENDING;
    final publishing = m.state == ChatState.PUBLISHING;
    final failed = m.state == ChatState.REPLY_FAILED;
    final limited =
        failed &&
        !state.isRemote &&
        state.group == null &&
        !m.author.startsWith('remote/') &&
        m.rateLimitDetail.isNotEmpty;
    final stopped = m.state == ChatState.REPLY_STOPPED;
    final content = working && state.book.hasToolApproval()
        ? '等待工具授权…'
        : working
        ? (partial.isEmpty ? '正在思考…' : partial)
        : m.text;
    final group = state.group;
    final to = group == null ? null : state.findAgent(m.target);
    // A relayed row can carry the sender's local avatar. Keep the group
    // consistent with the member panel, falling back for removed authors.
    final author = me ? null : state.findAgent(m.author);
    final clock = timeLabel(m.created).split(' ').last;
    final device = state.isRemote
        ? state.remoteDevice?.name
        : state.memberDeviceLabel(m.author);
    final role = author?.role ?? state.agent?.role;
    final portrait = group == null
        ? m.avatar
        : author?.member.avatar ?? m.avatar;
    return Padding(
      padding: EdgeInsets.only(bottom: state.prefs.compact ? 12 : 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: me ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: [
          if (!me) ...[
            ClipOval(child: Avatar(portrait, size: compact ? 30 : 36)),
            const SizedBox(width: 12),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment: me
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                if (!me) ...[
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(m.name, style: type(14, weight: FontWeight.w700)),
                      Text(
                        [
                          if (role != null &&
                              role.isNotEmpty &&
                              role != device &&
                              role != m.name)
                            role,
                          clock,
                          if (group != null &&
                              device != null &&
                              device.isNotEmpty)
                            device,
                        ].join('  ·  '),
                        style: type(12, color: muted),
                      ),
                    ],
                  ),
                  SizedBox(height: compact || group != null ? 4 : 8),
                ],
                Container(
                  padding: me
                      ? const EdgeInsets.symmetric(horizontal: 16, vertical: 10)
                      : EdgeInsets.zero,
                  decoration: me
                      ? BoxDecoration(
                          color: tint,
                          borderRadius: BorderRadius.circular(14),
                        )
                      : null,
                  child: !me && m.state == ChatState.POSTED
                      ? AgentReply(
                          content,
                          style: type(
                            state.prefs.largeText ? 18 : 16,
                            color: ink,
                            height: 1.6,
                          ),
                          formatText: _replyText,
                        )
                      : SelectableText.rich(
                          me
                              ? TextSpan(
                                  children: [
                                    if (to != null)
                                      TextSpan(
                                        text: '@${to.member.name}  ',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          color: forest,
                                        ),
                                      ),
                                    TextSpan(text: content),
                                  ],
                                )
                              : _replyText(content),
                          style: type(
                            state.prefs.largeText ? 18 : 16,
                            color: failed
                                ? danger
                                : stopped || working && partial.isEmpty
                                ? subtle
                                : ink,
                            height: 1.6,
                          ),
                        ),
                ),
                if (limited)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SelectableText(
                      m.rateLimitDetail,
                      style: type(13, color: subtle, height: 1.55),
                    ),
                  ),
                if (me)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, right: 3),
                    child: Text(clock, style: type(12, color: muted)),
                  ),
                if (m.citationState != CitationState.NOT_CITED)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(switch (m.citationState) {
                      CitationState.CITED_CHANGED => '原文已修改 · 保留发送时的摘录',
                      CitationState.CITED_DELETED => '原文已删除 · 保留发送时的摘录',
                      _ => '已引用 · 原文变动不会改写这条消息',
                    }, style: type(12, color: subtle)),
                  ),
                if (group != null && m.memoSummary.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(m.memoSummary, style: type(12, color: subtle)),
                  ),
                if (state.goalRevision != null &&
                    m.resultGoalId.isNotEmpty &&
                    m.resultVersion > 0)
                  TextButton.icon(
                    icon: Icon(LucideIcons.fileText, size: 15),
                    onPressed: () => _openResult(m),
                    label: Text('查看第 ${m.resultVersion} 版成果'),
                  ),
                if (remotePending || publishing)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(
                      publishing
                          ? '等待调度设备确认'
                          : state.book.queuedMessages.contains(m.sequence)
                          ? '本机待发 · 等待对方确认接收'
                          : state.isRemote && state.book.deviceOnly
                          ? '已送达 · 等待回复'
                          : '等待成员回复',
                      style: type(12, color: subtle),
                    ),
                  ),
                if (failed &&
                    !state.isRemote &&
                    !state.isGroupGuest &&
                    !m.author.startsWith('remote/'))
                  if (limited && _hasModelPicker)
                    QuickModelSelect(
                      state,
                      widget.models,
                      builder: (select) => TextButton.icon(
                        onPressed: select,
                        icon: const Icon(LucideIcons.cpu, size: 15),
                        label: const Text('切换模型'),
                      ),
                    )
                  else
                    TextButton.icon(
                      onPressed: widget.models,
                      icon: const Icon(LucideIcons.cpu, size: 15),
                      label: const Text('检查模型'),
                    ),
              ],
            ),
          ),
          if (me) ...[
            const SizedBox(width: 12),
            ClipOval(child: Avatar(5, size: compact ? 29 : 32)),
          ],
        ],
      ),
    );
  }

  // Only format emphasis. Model output must never load an external image,
  // open a link or construct interactive controls.
  TextSpan _replyText(String text) {
    final spans = <TextSpan>[];
    var start = 0;
    for (final match in RegExp(r'\*\*([^*\n]+)\*\*').allMatches(text)) {
      if (start < match.start) {
        spans.add(TextSpan(text: text.substring(start, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(1),
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      );
      start = match.end;
    }
    spans.add(TextSpan(text: text.substring(start)));
    return TextSpan(children: spans);
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        (event.logicalKey != LogicalKeyboardKey.enter &&
            event.logicalKey != LogicalKeyboardKey.numpadEnter) ||
        !draft.value.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    final keys = HardwareKeyboard.instance;
    if (keys.isShiftPressed ||
        (state.prefs.enterNewline &&
            !keys.isControlPressed &&
            !keys.isMetaPressed)) {
      return KeyEventResult.ignored;
    }
    unawaited(_send());
    return KeyEventResult.handled;
  }

  Widget _approval(AgentToolApproval request) {
    final target = request.targetDeviceId.isEmpty
        ? '本机'
        : request.targetDeviceId;
    final root = request.targetDeviceId.isNotEmpty
        ? '目标设备授权的工作目录'
        : request.rootDir.isEmpty
        ? '智能体私有目录'
        : request.rootDir;
    return Column(
      key: ValueKey(request.id),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${request.agentName} 请求执行工具',
          style: type(14, weight: FontWeight.w600),
        ),
        if (request.remoteOrigin)
          Text('此请求来自远端设备', style: type(13, color: danger)),
        Text('执行设备 · $target\n工作目录 · $root', style: type(12, color: subtle)),
        Text(
          '更改级别不会自动批准本次请求。工具结果将返回给当前模型。脚本可访问系统允许的其他路径。',
          style: type(12, color: subtle),
        ),
        const SizedBox(height: 6),
        DecoratedBox(
          decoration: BoxDecoration(
            color: tint,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: SelectableText(request.request, style: type(13)),
          ),
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (_, bounds) {
            final actions = Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: state.ready
                      ? () => state.decideTool(request.id, approve: false)
                      : null,
                  child: const Text('拒绝本次'),
                ),
                FilledButton(
                  onPressed: state.ready
                      ? () => state.decideTool(request.id, approve: true)
                      : null,
                  child: const Text('允许本次'),
                ),
              ],
            );
            if (!_hasToolMode) {
              return Align(alignment: Alignment.centerRight, child: actions);
            }
            return Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 4,
              children: [_toolMode(bounds.maxWidth < 400), actions],
            );
          },
        ),
      ],
    );
  }

  Widget _composer(double width, bool tight) {
    final compact = width < 495;
    final roomy =
        width >= 530 && MediaQuery.textScalerOf(context).scale(13) <= 16;
    final actionStyle = TextButton.styleFrom(
      foregroundColor: forest,
      textStyle: type(13, weight: FontWeight.w600),
      minimumSize: const Size(32, 34),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
    );
    final sendStyle = IconButton.styleFrom(
      backgroundColor: Theme.of(context).colorScheme.primary,
      foregroundColor: Theme.of(context).colorScheme.onPrimary,
      disabledBackgroundColor: line,
      disabledForegroundColor: muted,
      fixedSize: const Size.square(38),
      minimumSize: const Size.square(38),
      tapTargetSize: compact
          ? MaterialTapTargetSize.padded
          : MaterialTapTargetSize.shrinkWrap,
      shape: const CircleBorder(),
    );
    final hasDraft = draft.text.trim().isNotEmpty;
    final goalLabel = !hasDraft || state.agent != null
        ? '提交目标'
        : state.isDirectGoalGroup
        ? '交给成员'
        : '交给团队';
    final showGoalLabel =
        !compact ||
        (state.agent == null &&
            hasDraft &&
            width >= 360 &&
            MediaQuery.textScalerOf(context).scale(14) <= 18);
    final direct = state.agent;
    final remote = state.remoteAgent;
    final group = state.group;
    final modelMissing =
        !state.isRemote && _inference && !state.agentReady(_assigned);
    final busyElsewhere =
        !state.isRemote &&
        _inference &&
        !state.generating &&
        (state.book.pending != 0 || state.session.working);
    final groupUnavailable = group != null && !state.canPostGroup;
    final homeWaiting =
        group != null &&
        state.isGroupGuest &&
        state.canPostGroup &&
        state.groupHome?.reachable() != true;
    final memberUnavailable =
        group != null && target.isNotEmpty && !state.memberOnline(target);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!tight &&
            (state.isRemote
                ? !state.remoteOnline || state.generating
                : groupUnavailable ||
                      homeWaiting ||
                      memberUnavailable ||
                      modelMissing ||
                      !state.online ||
                      busyElsewhere))
          Row(
            children: [
              Icon(
                state.remoteSuspending
                    ? LucideIcons.moon
                    : (state.isRemote ? !state.remoteOnline : !state.online)
                    ? LucideIcons.wifiOff
                    : state.isRemote
                    ? LucideIcons.cloud
                    : LucideIcons.cpu,
                size: 16,
                color: subtle,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  !state.online
                      ? '本机 Harness 未连接，草稿会暂存在窗口中'
                      : state.directoryPaused &&
                            (state.isRemote ||
                                (group?.homeDeviceId.isNotEmpty == true &&
                                    group?.archived == false))
                      ? '设备目录重连中，草稿会保留，恢复后请手动发送'
                      : state.remoteUnavailable
                      ? '智能体已不在同账号目录中，历史消息和草稿会保留'
                      : state.isRemote &&
                            state.generating &&
                            state.book.deviceOnly
                      ? state.book.queuedMessages.contains(state.book.pending)
                            ? '仅在本机排队，等待对方确认接收，5 分钟后超时'
                            : '对方已收到消息，正在等待回复'
                      : state.isRemote &&
                            !state.remoteOnline &&
                            state.remoteQueueable
                      ? state.remoteSuspending
                            ? '设备休眠，发送后仅在本机排队，5 分钟后超时'
                            : '设备离线，发送后仅在本机排队，5 分钟后超时'
                      : state.remoteSuspending
                      ? '远端设备已报告休眠，草稿会保留'
                      : state.isRemote
                      ? !state.remoteOnline
                            ? '远端设备离线，草稿会保留'
                            : '远端设备正在处理消息…'
                      : groupUnavailable
                      ? state.groupPauseReason
                      : homeWaiting
                      ? '调度设备离线，发送后仅在本机排队，5 分钟后超时'
                      : memberUnavailable && state.canAddressMember(target)
                      ? '成员离线，发送后由调度设备在本机排队，5 分钟后超时'
                      : memberUnavailable
                      ? state.findAgent(target)?.hiddenFromAccount == true
                            ? '该智能体未向同账号设备开放'
                            : '所选成员离线，暂时不能 @'
                      : !state.session.supportsInference
                      ? '此设备暂不支持本机推理'
                      : modelMissing && _assigned?.harnessId.isNotEmpty == true
                      ? '此 Harness 已停用或不可用，可在设备设置中检查'
                      : modelMissing
                      ? '配置所选模型后即可回复'
                      : '本机正在处理其他请求，请稍候',
                  style: type(12, color: subtle),
                ),
              ),
              if (!state.isRemote &&
                  modelMissing &&
                  _assigned?.harnessId.isNotEmpty != true &&
                  state.online &&
                  state.session.supportsModels)
                TextButton(onPressed: widget.models, child: const Text('设置模型')),
            ],
          ),
        ListenableBuilder(
          listenable: focus,
          builder: (_, child) => AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 150),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: focus.hasFocus ? accent : line),
              boxShadow: [
                BoxShadow(
                  color: focus.hasFocus
                      ? accent.withValues(alpha: .12)
                      : Colors.transparent,
                  spreadRadius: 3,
                ),
                BoxShadow(
                  color: forest.withValues(alpha: _dark ? .02 : .055),
                  blurRadius: 24,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: child,
          ),
          child: Padding(
            padding: compact || tight
                ? EdgeInsets.fromLTRB(9, tight ? 0 : 4, 9, 6)
                : const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (state.selectedFacts.isNotEmpty) FactSummary(state),
                Focus(
                  onKeyEvent: _key,
                  child: TextField(
                    key: const ValueKey('message-input'),
                    controller: draft,
                    onChanged: _draftChanged,
                    focusNode: focus,
                    readOnly: state.saving,
                    minLines: tight ? 1 : 2,
                    maxLines: tight ? 1 : 5,
                    maxLength: 1500,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    style: type(state.prefs.largeText ? 18 : 16),
                    decoration: InputDecoration(
                      filled: false,
                      contentPadding: EdgeInsets.fromLTRB(
                        4,
                        tight ? 5 : 7,
                        4,
                        tight ? 4 : 7,
                      ),
                      isDense: true,
                      hintText: state.isRemote
                          ? '给${remote?.name ?? '远端智能体'}发消息…'
                          : direct == null
                          ? target.isEmpty
                                ? '发送只记录，@ 成员可获得回复'
                                : '向${_assigned?.member.name ?? '所选成员'}提问，回复全群可见'
                          : '给${direct.member.name}发消息…',
                      hintStyle: type(15, color: muted),
                      counterText: '',
                      border: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      enabledBorder: InputBorder.none,
                    ),
                  ),
                ),
                if (!tight && !compact) const Divider(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          if (_hasToolMode)
                            Flexible(child: _toolMode(compact))
                          else if (state.isRemote)
                            Text('远端私聊', style: type(13, color: forest))
                          else if (group != null)
                            Flexible(
                              child: PopupMenuButton<String>(
                                tooltip: '选择回复成员',
                                initialValue: target,
                                onSelected: (v) => setState(() => target = v),
                                itemBuilder: (_) => [
                                  const PopupMenuItem(
                                    value: '',
                                    child: Text('仅发送群消息'),
                                  ),
                                  for (final id in group.agentIds)
                                    PopupMenuItem(
                                      value: id,
                                      child: Text(
                                        '@${state.findAgent(id)?.member.name} · ${state.memberDeviceLabel(id)} · ${GroupActivity(state).member(id).phase.label}${id == group.lead ? ' · 负责人' : ''}',
                                      ),
                                    ),
                                ],
                                child: Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: compact ? 5 : 9,
                                    vertical: 7,
                                  ),
                                  decoration: BoxDecoration(
                                    border: Border.all(color: line),
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          target.isEmpty
                                              ? '@ 指定成员'
                                              : '@ ${_assigned?.member.name} · ${state.memberDeviceLabel(target)}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: type(
                                            13,
                                            color: forest,
                                            weight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                      if (!compact) ...[
                                        const SizedBox(width: 6),
                                        Icon(
                                          LucideIcons.chevronDown,
                                          size: 14,
                                          color: subtle,
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          if (group != null &&
                              roomy &&
                              target.isEmpty &&
                              !group.archived)
                            Container(
                              margin: const EdgeInsets.symmetric(horizontal: 8),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: tint,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '仅发送消息',
                                style: type(12, color: forest),
                              ),
                            ),
                          if (state.groupMemory != null && roomy)
                            Tooltip(
                              message: '群共享记忆',
                              child: TextButton.icon(
                                style: actionStyle,
                                icon: const Icon(
                                  LucideIcons.bookmark,
                                  size: 16,
                                ),
                                label: const Text('资料'),
                                onPressed: state.ready
                                    ? () => editGroupNote(context, state)
                                    : null,
                              ),
                            )
                          else if (state.groupMemory != null)
                            IconButton(
                              tooltip: '群共享记忆',
                              icon: const Icon(LucideIcons.bookmark, size: 17),
                              onPressed: state.ready
                                  ? () => editGroupNote(context, state)
                                  : null,
                            ),
                          if ((direct != null &&
                                  state.session.supportsInference) ||
                              (group != null &&
                                  state.supportsGroupGoal &&
                                  !group.archived)) ...[
                            const SizedBox(width: 6),
                            if (!showGoalLabel)
                              IconButton(
                                tooltip: goalLabel,
                                icon: Icon(LucideIcons.flag, size: 17),
                                onPressed: _canOpenGoal ? _submitGoal : null,
                              )
                            else
                              TextButton.icon(
                                style: actionStyle,
                                onPressed: _canOpenGoal ? _submitGoal : null,
                                icon: Icon(LucideIcons.flag, size: 15),
                                label: Text(goalLabel),
                              ),
                          ],
                        ],
                      ),
                    ),
                    if (_hasModelPicker) ...[
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          // Leave room for the private goal, tools and send buttons.
                          maxWidth: (width * (_hasToolMode ? .32 : .46)).clamp(
                            58.0,
                            280.0,
                          ),
                        ),
                        child: _modelButton(compact),
                      ),
                      const SizedBox(width: 6),
                    ],
                    if (state.generating &&
                        !state.isGroupGuest &&
                        !state.goalActive)
                      IconButton.filled(
                        style: sendStyle,
                        onPressed: state.ready ? state.cancel : null,
                        tooltip: '停止生成',
                        icon: Icon(LucideIcons.square, size: 16),
                      )
                    else
                      IconButton.filled(
                        style: sendStyle,
                        onPressed: !hasDraft || !_canSend ? null : _send,
                        tooltip: '发送消息',
                        icon: Icon(LucideIcons.arrowUp, size: 21),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
