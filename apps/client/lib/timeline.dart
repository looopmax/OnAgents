import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart' hide Action;
import 'package:lucide_icons/lucide_icons.dart';
import 'package:flutter/services.dart';
import 'package:onagents_demo/onagents_demo.dart';

import 'design.dart';
import 'dialogs.dart';
import 'session.dart';
import 'tasks.dart';

class Timeline extends StatefulWidget {
  const Timeline(this.room, this.session, {super.key});
  final Room room;
  final Session session;
  @override
  State<Timeline> createState() => _TimelineState();
}

class _TimelineState extends State<Timeline> {
  final _controller = ScrollController();
  // Keep a stable origin near the tail. Earlier messages grow upward,
  // so opening a long room never lays out the entire history to find its end.
  final _tailKey = GlobalKey();
  late int _origin = _initialOrigin();
  int _initialOrigin() =>
      (widget.room.posts.length - 10).clamp(0, widget.room.posts.length);
  bool _follow = true, _pendingScroll = false;
  late final StreamPosts live = widget.session.live(widget.room.spec.id);

  @override
  void initState() {
    super.initState();
    live.addListener(_bottom);
    _bottom();
  }

  void _bottom() {
    if (!_follow || _pendingScroll) return;
    _pendingScroll = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pendingScroll = false;
      if (mounted &&
          _follow &&
          _controller.hasClients &&
          _controller.position.extentAfter > .1) {
        _controller.jumpTo(_controller.position.maxScrollExtent);
      }
    });
  }

  @override
  void didUpdateWidget(Timeline old) {
    super.didUpdateWidget(old);
    if (widget.room.posts.length < _origin) {
      _origin = _initialOrigin();
      _follow = true;
    }
    if (old.room.posts.length != widget.room.posts.length ||
        old.room.current?.phase != widget.room.current?.phase) {
      if (widget.room.posts.lastOrNull?.author == 'me') _follow = true;
      _bottom();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    live.removeListener(_bottom);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room, workspace = widget.session.workspace!;
    final current = room.current;
    final compact = MediaQuery.sizeOf(context).width < 600;
    final waiting =
        current?.phase == Phase.REQUESTED || current?.phase == Phase.DECLINED;
    if (room.posts.isEmpty) {
      final direct = room.spec.direct;
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (direct)
                Avatar(workspace.member(room.spec.lead).style, size: 68)
              else
                AvatarStack(
                  room.spec.members.map(workspace.member).toList(),
                  size: 60,
                ),
              const SizedBox(height: 18),
              Text(
                workspace.title(room.spec),
                style: type(22, weight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                direct
                    ? workspace.member(room.spec.lead).instructions
                    : '向成员打个招呼，或一起完成一份周报。',
                textAlign: TextAlign.center,
                style: type(14, color: subtle),
              ),
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: widget.session.ready
                    ? () => startTask(context, widget.session, room)
                    : null,
                icon: const Icon(LucideIcons.listPlus, size: 17),
                label: const Text('试做项目周报'),
              ),
            ],
          ),
        ),
      );
    }
    Widget buildEntry(BuildContext context, int i) {
      if (i == 0) {
        return Padding(
          padding: EdgeInsets.only(bottom: compact ? 15 : 23, top: 3),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(width: 38, child: Divider()),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Text(
                  '今天',
                  style: type(12, color: muted, weight: FontWeight.w500),
                ),
              ),
              const SizedBox(width: 38, child: Divider()),
            ],
          ),
        );
      }
      if (i <= room.posts.length) {
        final post = room.posts[i - 1];
        if (post.replyTo.isNotEmpty) {
          if (i > 1 && room.posts[i - 2].replyTo.isNotEmpty) {
            return const SizedBox.shrink();
          }
          final discussion = room.posts
              .skip(i - 1)
              .takeWhile((p) => p.replyTo.isNotEmpty)
              .toList();
          return _Discussion(discussion, workspace, key: ValueKey(post.id));
        }
        final reportTask = post.version == 0
            ? null
            : room.tasks.firstWhere((t) => t.id == post.taskId);
        return Message(
          post,
          workspace,
          reportTask == null
              ? null
              : () => openReport(
                  context,
                  room,
                  reportTask,
                  version: post.version,
                ),
          citations: reportTask?.sources.length ?? 0,
        );
      }
      if (waiting) {
        return Padding(
          padding: EdgeInsets.only(left: compact ? 0 : 56, bottom: 10),
          child: Align(
            alignment: Alignment.centerLeft,
            child: ApprovalCard(room, key: ValueKey(current!.id)),
          ),
        );
      }
      if (current?.phase == Phase.RUNNING) {
        return ListenableBuilder(
          listenable: live.structure,
          builder: (ctx, _) => Column(
            children: [
              for (final post in live.posts)
                RepaintBoundary(
                  child: Message(
                    post,
                    workspace,
                    null,
                    stream: live.textFor(post.id),
                  ),
                ),
              if (live.posts.isEmpty)
                const LinearProgressIndicator(minHeight: 2),
            ],
          ),
        );
      }
      if (current?.phase == Phase.PAUSED) {
        return Center(
          child: OutlinedButton.icon(
            onPressed: widget.session.ready
                ? () => widget.session.submit(Action.RESUME, room: room)
                : null,
            icon: const Icon(LucideIcons.play),
            label: const Text('恢复任务'),
          ),
        );
      }
      return const SizedBox.shrink();
    }

    final horizontal = compact ? 16.0 : 36.0;
    return NotificationListener<UserScrollNotification>(
      onNotification: (n) {
        if (n.depth == 0) _follow = n.metrics.extentAfter < 42;
        return false;
      },
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: horizontal),
        child: CustomScrollView(
          controller: _controller,
          center: _tailKey,
          slivers: [
            if (_origin > 0)
              SliverList.builder(
                itemBuilder: (context, i) =>
                    buildEntry(context, _origin - 1 - i),
                itemCount: _origin,
              ),
            SliverPadding(
              key: _tailKey,
              padding: EdgeInsets.only(top: _origin == 0 ? 18 : 0, bottom: 12),
              sliver: SliverList.builder(
                itemBuilder: (context, i) => buildEntry(context, _origin + i),
                itemCount: room.posts.length + 2 - _origin,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Discussion extends StatefulWidget {
  const _Discussion(this.posts, this.ws, {super.key});
  final List<Post> posts;
  final Workspace ws;
  @override
  State<_Discussion> createState() => _DiscussionState();
}

class _DiscussionState extends State<_Discussion> {
  bool expanded = false;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 40),
          child: TextButton.icon(
            onPressed: () => setState(() => expanded = !expanded),
            icon: Icon(
              expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
              size: 19,
            ),
            label: Text('成员讨论 · ${widget.posts.length} 条'),
          ),
        ),
        if (expanded)
          for (final p in widget.posts) Message(p, widget.ws, null),
      ],
    ),
  );
}

class Message extends StatelessWidget {
  const Message(
    this.post,
    this.ws,
    this.open, {
    super.key,
    this.stream,
    this.citations = 0,
  });
  final Post post;
  final Workspace ws;
  final VoidCallback? open;
  final ValueListenable<String>? stream;
  final int citations;
  @override
  Widget build(BuildContext context) {
    final mine = post.author == 'me';
    if (post.author == 'system') {
      return Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Center(
          child: Text(
            post.text,
            textAlign: TextAlign.center,
            style: type(12, color: subtle),
          ),
        ),
      );
    }
    final agent = mine ? null : ws.member(post.author);
    final compact = MediaQuery.sizeOf(context).width < 600;
    final textStyle = type(
      compact ? 15 : 16,
      color: mine ? forest : ink,
      height: 1.7,
    );
    return Padding(
      padding: EdgeInsets.only(bottom: compact ? 18 : 25),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        textDirection: mine ? TextDirection.rtl : TextDirection.ltr,
        children: [
          RepaintBoundary(
            child: Avatar(agent?.style ?? -1, size: compact ? 36 : 42),
          ),
          SizedBox(width: compact ? 11 : 14),
          Flexible(
            child: Column(
              crossAxisAlignment: mine
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                if (!mine)
                  Wrap(
                    spacing: 9,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        agent!.name,
                        style: type(15, weight: FontWeight.bold),
                      ),
                      Text(agent.role, style: type(12.5, color: subtle)),
                      const Dot(Color(0xffc3ccc7), size: 3),
                      Text(post.time, style: type(12, color: muted)),
                    ],
                  ),
                if (!mine) const SizedBox(height: 5),
                Container(
                  constraints: const BoxConstraints(maxWidth: 550),
                  padding: mine
                      ? const EdgeInsets.symmetric(horizontal: 17, vertical: 13)
                      : null,
                  margin: EdgeInsets.only(
                    left: mine ? (compact ? 10 : 42) : 0,
                    right: mine ? 0 : 8,
                  ),
                  decoration: mine
                      ? const BoxDecoration(
                          color: Color(0xffe4f2e9),
                          borderRadius: BorderRadius.only(
                            topLeft: Radius.circular(15),
                            topRight: Radius.circular(4),
                            bottomLeft: Radius.circular(15),
                            bottomRight: Radius.circular(15),
                          ),
                        )
                      : null,
                  child: stream == null
                      ? Text(post.text, style: textStyle)
                      : RepaintBoundary(
                          child: ValueListenableBuilder<String>(
                            valueListenable: stream!,
                            builder: (_, text, _) =>
                                Text('$text ▍', style: textStyle),
                          ),
                        ),
                ),
                if (mine)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(post.time, style: type(12, color: muted)),
                  ),
                if (open != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: _ReportTile(
                      version: post.version,
                      citations: citations,
                      onOpen: open!,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReportTile extends StatelessWidget {
  const _ReportTile({
    required this.version,
    required this.citations,
    required this.onOpen,
  });
  final int version, citations;
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(14));
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 336),
      child: Semantics(
        button: true,
        container: true,
        child: Material(
          color: paper,
          shape: const RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(color: line),
          ),
          child: InkWell(
            borderRadius: radius,
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: tint,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(
                      LucideIcons.fileText,
                      color: forest,
                      size: 23,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '打开项目周报 v$version',
                          style: type(15, weight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          citations == 0
                              ? '没有可引用的资料'
                              : '$citations 份出处  ·  ${citations < 3 ? '部分待核实' : '已完成审校'}',
                          style: type(12, color: subtle),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(LucideIcons.arrowUpRight, size: 19, color: accent),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class Composer extends StatefulWidget {
  const Composer(this.session, this.room, {required this.short, super.key});
  final bool short;
  final Session session;
  final Room room;
  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  late final controller = TextEditingController(
    text: widget.session.drafts[widget.room.spec.id],
  );
  final focus = FocusNode();

  @override
  void dispose() {
    controller.dispose();
    focus.dispose();
    super.dispose();
  }

  void send() {
    final value = controller.text.trim();
    if (!widget.session.ready ||
        value.isEmpty ||
        controller.value.composing.isValid) {
      return;
    }
    final ws = widget.session.workspace!;
    final who = widget.room.spec.members
        .map(ws.member)
        .where((a) => value == '@${a.name}' || value.startsWith('@${a.name} '))
        .firstOrNull;
    if (widget.session.submit(
      Action.CHAT,
      room: widget.room,
      text: value,
      target: who?.id,
    )) {
      controller.clear();
      widget.session.drafts.remove(widget.room.spec.id);
      focus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session, room = widget.room;
    final compact = MediaQuery.sizeOf(context).width < 600;
    final ws = session.workspace!;
    final mention = PopupMenuButton<Agent>(
      tooltip: '提及成员',
      icon: const Icon(LucideIcons.atSign, size: 20),
      position: PopupMenuPosition.over,
      onSelected: (a) {
        final remaining = controller.text.replaceFirst(RegExp(r'^@\S+\s*'), '');
        controller.text = '@${a.name} $remaining';
        widget.session.drafts[room.spec.id] = controller.text;
        focus.requestFocus();
      },
      itemBuilder: (_) => [
        for (final a in room.spec.members.map(ws.member))
          PopupMenuItem(
            value: a,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Avatar(a.style, size: 24),
                const SizedBox(width: 8),
                Flexible(child: Text(a.name)),
              ],
            ),
          ),
      ],
    );
    final start = session.ready
        ? () => startTask(context, session, room)
        : null;
    final sendButton = ValueListenableBuilder(
      valueListenable: controller,
      builder: (_, v, child) => IconButton.filled(
        tooltip: '发送消息',
        onPressed: session.ready && v.text.trim().isNotEmpty ? send : null,
        style: IconButton.styleFrom(
          foregroundColor: Colors.white,
          backgroundColor: accent,
          disabledForegroundColor: Colors.white,
          disabledBackgroundColor: const Color(0xff9cb8ac),
          shape: const CircleBorder(),
          minimumSize: const Size(37, 37),
        ),
        icon: const Icon(LucideIcons.arrowUp, size: 21),
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        compact ? 12 : 30,
        8,
        compact ? 12 : 30,
        widget.short
            ? 4
            : compact
            ? 10
            : 22,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(19),
          border: Border.all(color: const Color(0xffd8e1db)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0e183329),
              blurRadius: 18,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Padding(
          padding: widget.short
              ? const EdgeInsets.symmetric(horizontal: 6, vertical: 2)
              : const EdgeInsets.fromLTRB(14, 9, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CallbackShortcuts(
                bindings: compact
                    ? {}
                    : {
                        const SingleActivator(LogicalKeyboardKey.enter): () {
                          if (!controller.value.composing.isValid) send();
                        },
                      },
                child: TextField(
                  key: const Key('composer'),
                  controller: controller,
                  focusNode: focus,
                  minLines: 1,
                  maxLines: widget.short ? 1 : 3,
                  maxLength: 500,
                  onChanged: (s) => session.drafts[room.spec.id] = s,
                  style: type(15),
                  decoration: InputDecoration(
                    prefixIcon: widget.short
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!room.spec.direct) mention,
                              IconButton(
                                tooltip: '发起任务',
                                onPressed: start,
                                icon: const Icon(
                                  LucideIcons.listPlus,
                                  size: 20,
                                  color: accent,
                                ),
                              ),
                            ],
                          )
                        : null,
                    suffixIcon: widget.short ? sendButton : null,
                    hintText: session.online
                        ? room.spec.direct
                              ? '发送消息…'
                              : '输入消息，@ 提及成员…'
                        : '离线中，可编辑本机草稿',
                    hintStyle: type(15, color: muted),
                    counterText: '',
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.fromLTRB(5, 9, 4, 10),
                  ),
                ),
              ),
              if (!widget.short)
                Row(
                  children: [
                    if (!room.spec.direct) mention,
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          style: TextButton.styleFrom(
                            backgroundColor: surface,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                          ),
                          onPressed: start,
                          icon: const Icon(LucideIcons.listPlus, size: 17),
                          label: const Text(
                            '发起任务',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                    if (MediaQuery.sizeOf(context).width > 1120)
                      Text('Enter 发送', style: type(12, color: muted)),
                    const SizedBox(width: 9),
                    sendButton,
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
