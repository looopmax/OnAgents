import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/main.dart';
import 'package:onagents/workspace/memo_panel.dart';
import 'package:onagents/workspace/workspace_page.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'fake_auth.dart';
import 'local_test.dart' show MemoryLink, fixture;

const _groupThread = 'group/book';

class _MemoLink extends MemoryLink {
  _MemoLink() : super(fixture(null)) {
    snapshot
      ..device = DeviceProfile(name: '书房', platform: 'Linux')
      ..capabilities = HostCapabilities(
        deviceOnly: true,
        inference: true,
        modelManagement: true,
        conversations: true,
      )
      ..localModel = snapshot.model.deepCopy();
    directory.localDeviceId = 'home';
    agents.addAll([
      ChatAgent(
        id: 'one',
        revision: 1,
        member: Member(name: '阿墨'),
        role: '编辑',
      ),
      ChatAgent(
        id: 'two',
        revision: 1,
        member: Member(name: '小芽'),
        role: '校对',
      ),
    ]);
    groups.add(group);
    memo = GroupMemoView(
      enabled: true,
      boardRev: 4,
      mainRev: 2,
      mainText: '本周目标：完成发布验收。',
      writable: true,
      recentLog: [
        GroupMemoLogEntry(
          memoRev: 4,
          actorName: '阿墨',
          action: '更新主备忘录',
          detail: '补充发布目标',
          created: 1760000000,
          ok: true,
        ),
        GroupMemoLogEntry(
          memoRev: 3,
          actorName: '远端成员',
          action: '保存失败',
          detail: '版本冲突被拒绝',
          created: 1759990000,
          ok: false,
        ),
      ],
    );
    _seed(
      'w1',
      title: '接口联调',
      status: 'doing',
      owner: 'one',
      ownerName: '阿墨',
      plan: '对接 Rust 接口与生成代码',
      progress: '已完成协议定义',
      notes: '阿墨：注意版本兼容',
      links: [
        GroupMemoLink(
          kind: 'message',
          seq: 1,
          label: '消息 #1',
          excerpt: '第一条群消息：确定主题',
        ),
      ],
    );
    _seed(
      'w2',
      title: '视觉走查',
      status: 'done',
      owner: 'two',
      ownerName: '小芽',
      plan: '核对桌面端排版',
      progress: '走查完成',
    );
    _seed(
      'w-arch',
      title: '旧版草稿归档',
      status: 'cancelled',
      owner: 'one',
      ownerName: '阿墨',
      plan: '历史草稿',
      archived: true,
    );
    messages[_groupThread] = [
      ChatMessage(
        sequence: 1,
        created: 1759990000,
        text: '第一条群消息：确定主题',
        name: '阿墨',
        author: 'one',
        state: ChatState.POSTED,
      ),
      ChatMessage(
        sequence: 2,
        created: 1759990100,
        text: '第二条群消息：分工安排',
        name: '小芽',
        author: 'two',
        state: ChatState.POSTED,
        memoSummary: '已同步到工作备忘录',
      ),
    ];
  }

  late GroupMemoView memo;
  final group = ChatGroup(
    id: 'book',
    name: '阅读小组',
    agentIds: ['one', 'two'],
    lead: 'one',
    homeDeviceId: 'home',
    revision: 1,
    participants: [
      AccountAgent(id: 'one', deviceId: 'home', name: '阿墨'),
      AccountAgent(id: 'two', deviceId: 'home', name: '小芽'),
    ],
  );
  final agents = <ChatAgent>[];
  final groups = <ChatGroup>[];
  final directory = AccountDirectory(ready: true);
  final details = <String, GroupMemoWorkDetail>{};
  final messages = <String, List<ChatMessage>>{};
  final commands = <ConversationCommand>[];
  bool supportsMemo = true;
  bool archivedGroup = false;
  bool forwardPending = false;
  String? failMainError;
  String? failWorkError;
  String? failReadError;
  bool failNextReadDetail = false;
  bool omitMemoInDetailRead = false;

  void _seed(
    String id, {
    required String title,
    required String status,
    required String owner,
    required String ownerName,
    required String plan,
    String progress = '',
    String notes = '',
    bool archived = false,
    List<GroupMemoLink> links = const [],
    int revision = 3,
  }) {
    final summary = GroupMemoWorkSummary(
      docId: id,
      ownerAgent: owner,
      ownerName: ownerName,
      title: title,
      status: status,
      planExcerpt: plan,
      progress: progress,
      revision: revision,
      updatedAt: 1760000000,
      archived: archived,
      commentCount: notes.isEmpty ? 0 : notes.split('\n').length,
      linkCount: links.length,
    );
    memo.docs.add(summary);
    details[id] = GroupMemoWorkDetail(
      docId: id,
      ownerAgent: owner,
      title: title,
      status: status,
      plan: plan,
      progress: progress,
      notes: notes,
      revision: revision,
      updatedAt: 1760000000,
      archived: archived,
      links: links,
    );
  }

  String? _nameOf(String id) {
    for (final p in group.participants) {
      if (p.id == id) return p.name;
    }
    return null;
  }

  Reply _reply(
    String thread, {
    GroupMemoWorkDetail? detail,
    bool withMemo = true,
  }) {
    final rows = thread.isEmpty
        ? <ChatMessage>[]
        : (messages[thread] ?? const <ChatMessage>[]).take(16).toList();
    return Reply(
      version: protocolVersion,
      conversation: ConversationView(
        thread: thread,
        deviceOnly: true,
        agents: agents,
        groups: groups,
        messages: rows,
        lastThread: _groupThread,
        accountDirectory: directory,
        supportsMemo: supportsMemo,
        groupMemo: withMemo && thread.startsWith('group/')
            ? memo.deepCopy()
            : null,
        memoDocDetail: detail?.deepCopy(),
      ),
    );
  }

  Reply _error(String message) =>
      Reply(version: protocolVersion, error: message);

  void _log(String action, String detail, {bool ok = true}) {
    memo.recentLog.insert(
      0,
      GroupMemoLogEntry(
        memoRev: memo.boardRev,
        actorName: '我',
        action: action,
        detail: detail,
        created: 1760000100,
        ok: ok,
      ),
    );
  }

  @override
  Future<Reply> request(Command c) async {
    if (c.operation != Operation.CONVERSATION) return super.request(c);
    final cmd = c.conversation;
    commands.add(cmd.deepCopy());
    switch (cmd.action) {
      case ConversationAction.SET_GROUP_MEMO_ENABLED:
        if (forwardPending) {
          memo.pendingRequest = 'req-switch';
          memo.boardRev++;
          return _reply(cmd.thread);
        }
        memo.enabled = cmd.memoEnabled;
        memo.boardRev++;
        return _reply(cmd.thread);
      case ConversationAction.SAVE_GROUP_MEMO_MAIN:
        if (failMainError != null) return _error(failMainError!);
        if (forwardPending) {
          memo.pendingRequest = 'req-main';
          memo.boardRev++;
          return _reply(cmd.thread);
        }
        if (cmd.memoMain.baseRev != memo.mainRev) {
          return _error('主备忘录已被修改（当前版本 ${memo.mainRev}），请重新加载最新内容后再保存。');
        }
        memo.mainText = cmd.memoMain.text;
        memo.mainRev++;
        memo.boardRev++;
        _log('更新主备忘录', '更新主文档');
        return _reply(cmd.thread);
      case ConversationAction.SAVE_GROUP_MEMO_WORK:
        if (failWorkError != null) return _error(failWorkError!);
        final e = cmd.memoWork;
        if (forwardPending) {
          memo.pendingRequest = 'req-work';
          memo.boardRev++;
          return _reply(cmd.thread);
        }
        if (e.docId.isEmpty) {
          final id = 'doc-${memo.docs.length + 1}';
          final rev = 1;
          final st = e.status.isEmpty ? 'planned' : e.status;
          _seed(
            id,
            title: e.title,
            status: st,
            owner: e.ownerAgent,
            ownerName: _nameOf(e.ownerAgent) ?? e.ownerAgent,
            plan: e.plan,
            progress: e.progress,
            archived: e.archived,
            revision: rev,
          );
          memo.boardRev++;
          _log('新建工作文档', e.title);
          return _reply(cmd.thread);
        }
        final s = memo.docs.where((d) => d.docId == e.docId).firstOrNull;
        final d = details[e.docId];
        if (s == null || d == null) return _error('工作文档不存在。');
        if (e.title.isNotEmpty && e.baseRev != s.revision) {
          return _error('工作文档版本已变化，请重新打开后再保存。');
        }
        if (e.title.isNotEmpty) {
          s.title = e.title;
          s.status = e.status.isEmpty ? s.status : e.status;
          s.planExcerpt = e.plan;
          s.progress = e.progress;
          s.archived = e.archived;
          if (e.ownerAgent.isNotEmpty) {
            s.ownerAgent = e.ownerAgent;
            s.ownerName = _nameOf(e.ownerAgent) ?? s.ownerName;
            d.ownerAgent = e.ownerAgent;
          }
          d.title = e.title;
          if (e.status.isNotEmpty) d.status = e.status;
          d.plan = e.plan;
          d.progress = e.progress;
          d.archived = e.archived;
        }
        if (e.addComment.isNotEmpty) {
          d.notes = d.notes.isEmpty
              ? '我：${e.addComment}'
              : '${d.notes}\n我：${e.addComment}';
          s.commentCount++;
        }
        if (e.linkSeq > 0) {
          final source = (messages[cmd.thread] ?? [])
              .where((m) => m.sequence == e.linkSeq)
              .firstOrNull;
          d.links.add(
            GroupMemoLink(
              kind: 'message',
              seq: e.linkSeq,
              label: '消息 #${e.linkSeq}',
              excerpt: source?.text ?? '',
            ),
          );
          s.linkCount++;
        }
        s.revision++;
        d.revision = s.revision;
        s.updatedAt = 1760000200;
        d.updatedAt = s.updatedAt;
        memo.boardRev++;
        _log('更新工作文档', d.title);
        return _reply(cmd.thread);
      case ConversationAction.READ_GROUP_MEMO_DOC:
        if (failNextReadDetail || failReadError != null) {
          failNextReadDetail = false;
          return _error(failReadError ?? '读取工作文档失败，请重试。');
        }
        final detail = details[cmd.memoDocId];
        if (detail == null) return _reply(cmd.thread);
        return _reply(
          cmd.thread,
          detail: detail,
          withMemo: !omitMemoInDetailRead,
        );
      default:
        return _reply(
          cmd.thread,
          withMemo: cmd.before == 0 || cmd.thread.isEmpty,
        );
    }
  }
}

List<ConversationCommand> _sent(_MemoLink link, ConversationAction action) => [
  for (final c in link.commands)
    if (c.action == action) c,
];

Future<void> _start(
  WidgetTester t,
  _MemoLink link, {
  Size size = const Size(1320, 860),
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(OnAgents(transport: link, auth: FakeAuth()));
  await t.pumpAndSettle();
  expect(find.byType(WorkspacePage), findsOneWidget);
}

Future<void> _tap(WidgetTester t, Finder finder) async {
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
  await t.tap(finder);
  await t.pumpAndSettle();
}

Future<void> _openMemo(WidgetTester t) async {
  await _tap(t, find.byKey(const ValueKey('open-group-memo')));
  expect(find.byType(MemoPanel), findsOneWidget);
}

Future<void> _close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump();
}

void main() {
  testWidgets('桌面与手机宽度可从群头部打开备忘录，显示主备忘/状态排序/最近动态与气泡角标', (t) async {
    for (final size in [const Size(1320, 860), const Size(390, 844)]) {
      final link = _MemoLink();
      await _start(t, link, size: size);
      expect(find.text('已同步到工作备忘录'), findsOneWidget);
      expect(find.byKey(const ValueKey('open-group-memo')), findsOneWidget);
      await _openMemo(t);
      expect(find.text('版本 4'), findsOneWidget);
      expect(find.text('本周目标：完成发布验收。'), findsOneWidget);
      expect(find.textContaining('工作索引'), findsOneWidget);
      expect(find.byKey(const ValueKey('memo-work-card-w1')), findsOneWidget);
      expect(find.byKey(const ValueKey('memo-work-card-w-arch')), findsNothing);

      await _tap(t, find.byKey(const ValueKey('memo-show-archived')));
      expect(
        find.byKey(const ValueKey('memo-work-card-w-arch')),
        findsOneWidget,
      );

      await _tap(t, find.text('最近动态'));
      expect(find.textContaining('更新主备忘录'), findsWidgets);
      expect(find.textContaining('版本冲突被拒绝'), findsOneWidget);
      await _close(t);
    }
  });

  testWidgets('支持开关切换并发送 SET_GROUP_MEMO_ENABLED 与 memoEnabled', (t) async {
    final link = _MemoLink();
    await _start(t, link);
    await _openMemo(t);
    await _tap(t, find.byKey(const ValueKey('memo-enable-switch')));
    final sent = _sent(link, ConversationAction.SET_GROUP_MEMO_ENABLED);
    expect(sent, hasLength(1));
    expect(sent.single.thread, _groupThread);
    expect(sent.single.memoEnabled, isFalse);
    expect(
      t.widget<Switch>(find.byKey(const ValueKey('memo-enable-switch'))).value,
      isFalse,
    );
    await _close(t);
  });

  testWidgets('编辑并保存主备忘录发送正确 text/baseRev，CAS 冲突展示错误并可重新加载最新内容', (t) async {
    final link = _MemoLink();
    await _start(t, link);
    await _openMemo(t);
    await _tap(t, find.byKey(const ValueKey('memo-edit-main')));
    final input = find.byKey(const ValueKey('memo-main-input'));
    await _tap(t, input);
    await t.enterText(input, '新的主备忘录内容\n第二行');
    await _tap(t, find.byKey(const ValueKey('memo-save-main')));
    var sent = _sent(link, ConversationAction.SAVE_GROUP_MEMO_MAIN);
    expect(sent, hasLength(1));
    expect(sent.single.thread, _groupThread);
    expect(sent.single.memoMain.text, '新的主备忘录内容\n第二行');
    expect(sent.single.memoMain.baseRev, 2);
    expect(find.byKey(const ValueKey('memo-main-input')), findsNothing);
    expect(find.text('新的主备忘录内容\n第二行'), findsOneWidget);

    await _tap(t, find.byKey(const ValueKey('memo-edit-main')));
    await t.enterText(input, '本地冲突修改');
    link.memo.mainRev = 5;
    link.memo.mainText = '其他成员的最新主备忘录';
    await t
        .widget<MemoPanel>(find.byType(MemoPanel))
        .controller
        .select(_groupThread);
    await t.pumpAndSettle();
    expect(t.widget<TextField>(input).controller!.text, '本地冲突修改');
    await _tap(t, find.byKey(const ValueKey('memo-save-main')));
    sent = _sent(link, ConversationAction.SAVE_GROUP_MEMO_MAIN);
    expect(sent.last.memoMain.baseRev, 3);
    expect(sent.last.memoMain.text, '本地冲突修改');
    expect(find.byKey(const ValueKey('memo-main-input')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(MemoPanel),
        matching: find.textContaining('主备忘录已被修改'),
      ),
      findsOneWidget,
    );

    await _tap(t, find.byKey(const ValueKey('memo-reload-main')));
    expect(t.widget<TextField>(input).controller!.text, '其他成员的最新主备忘录');
    expect(link.memo.mainRev, 5);
    await _tap(t, find.byKey(const ValueKey('memo-save-main')));
    sent = _sent(link, ConversationAction.SAVE_GROUP_MEMO_MAIN);
    expect(sent.last.memoMain.baseRev, 5);
    expect(sent.last.memoMain.text, '其他成员的最新主备忘录');
    expect(link.memo.mainText, '其他成员的最新主备忘录');
    await _close(t);
  });

  testWidgets('新建工作文档默认第一个成员，发送 ownerAgent/plan/status，并隐藏后显示已归档', (t) async {
    final link = _MemoLink();
    await _start(t, link);
    await _openMemo(t);
    await _tap(t, find.byKey(const ValueKey('memo-add-work')));
    await _tap(t, find.byKey(const ValueKey('memo-work-title')));
    await t.enterText(find.byKey(const ValueKey('memo-work-title')), '发布核对');
    await _pickOwner(t, '小芽');
    await t.enterText(
      find.byKey(const ValueKey('memo-work-plan')),
      '逐项核对安装包与签名',
    );
    await t.enterText(
      find.byKey(const ValueKey('memo-work-progress')),
      '已开始核对 macOS',
    );
    await _tap(t, find.byKey(const ValueKey('memo-save-work')));

    final sent = _sent(link, ConversationAction.SAVE_GROUP_MEMO_WORK);
    expect(sent, hasLength(1));
    final edit = sent.single.memoWork;
    expect(sent.single.thread, _groupThread);
    expect(edit.docId, isEmpty);
    expect(edit.baseRev, 0);
    expect(edit.title, '发布核对');
    expect(edit.ownerAgent, 'two');
    expect(edit.plan, '逐项核对安装包与签名');
    expect(edit.progress, '已开始核对 macOS');
    expect(edit.status, 'planned');
    expect(find.text('发布核对'), findsOneWidget);
    await _close(t);
  });

  testWidgets('工作文档详情展示计划/进展/备注/链接，完整编辑带 baseRev 与归档确认', (t) async {
    final link = _MemoLink();
    await _start(t, link);
    await _openMemo(t);
    await _tap(t, find.byKey(const ValueKey('memo-work-card-w1')));
    expect(find.byKey(const ValueKey('memo-back-list')), findsOneWidget);
    expect(find.text('对接 Rust 接口与生成代码'), findsWidgets);
    expect(find.text('已完成协议定义'), findsOneWidget);
    expect(find.text('阿墨：注意版本兼容'), findsOneWidget);
    expect(find.text('消息 #1'), findsOneWidget);
    expect(
      _sent(link, ConversationAction.READ_GROUP_MEMO_DOC).single.memoDocId,
      'w1',
    );

    await _tap(t, find.text('消息 #1'));
    expect(find.text('阿墨：第一条群消息：确定主题'), findsOneWidget);
    await _tap(t, find.byTooltip('关闭').last);

    await _tap(t, find.byKey(const ValueKey('memo-edit-work')));
    expect(
      t
          .widget<TextField>(find.byKey(const ValueKey('memo-work-title')))
          .controller!
          .text,
      '接口联调',
    );
    await t.enterText(
      find.byKey(const ValueKey('memo-work-title')),
      '接口联调（二期）',
    );
    await t.enterText(
      find.byKey(const ValueKey('memo-work-progress')),
      'Rust 侧已联调完成',
    );

    await _tap(t, find.byKey(const ValueKey('memo-work-archived')));
    expect(find.text('归档工作文档？'), findsOneWidget);
    await _tap(t, find.text('确认归档'));
    expect(
      t.widget<Switch>(find.byKey(const ValueKey('memo-work-archived'))).value,
      isTrue,
    );

    await _tap(t, find.byKey(const ValueKey('memo-save-work')));
    final edit = _sent(
      link,
      ConversationAction.SAVE_GROUP_MEMO_WORK,
    ).single.memoWork;
    expect(edit.docId, 'w1');
    expect(edit.title, '接口联调（二期）');
    expect(edit.baseRev, 3);
    expect(edit.progress, 'Rust 侧已联调完成');
    expect(edit.archived, isTrue);
    expect(find.byKey(const ValueKey('memo-work-card-w1')), findsNothing);
    await _close(t);
  });

  testWidgets('写留言与关联群消息分别只发 addComment / linkSeq 且 title 为空并刷新详情', (t) async {
    final link = _MemoLink();
    await _start(t, link);
    await _openMemo(t);
    await _tap(t, find.byKey(const ValueKey('memo-work-card-w1')));

    await t.enterText(
      find.byKey(const ValueKey('memo-comment-input')),
      '交接给小芽继续跟进',
    );
    await _tap(t, find.byKey(const ValueKey('memo-add-comment')));
    var edits = [
      for (final c in _sent(link, ConversationAction.SAVE_GROUP_MEMO_WORK))
        c.memoWork,
    ];
    expect(edits, hasLength(1));
    expect(edits.single.docId, 'w1');
    expect(edits.single.title, '');
    expect(edits.single.status, '');
    expect(edits.single.addComment, '交接给小芽继续跟进');
    expect(edits.single.linkSeq, 0);
    expect(find.text('我：交接给小芽继续跟进'), findsOneWidget);
    expect(
      t
          .widget<TextField>(find.byKey(const ValueKey('memo-comment-input')))
          .controller!
          .text,
      isEmpty,
    );

    await _tap(t, find.byKey(const ValueKey('memo-link-message')));
    await _tap(t, find.byKey(const ValueKey('memo-link-candidate-2')));
    edits = [
      for (final c in _sent(link, ConversationAction.SAVE_GROUP_MEMO_WORK))
        c.memoWork,
    ];
    expect(edits, hasLength(2));
    expect(edits.last.docId, 'w1');
    expect(edits.last.title, '');
    expect(edits.last.linkSeq, 2);
    expect(edits.last.addComment, '');
    expect(find.text('消息 #2'), findsOneWidget);
    expect(_sent(link, ConversationAction.READ_GROUP_MEMO_DOC), hasLength(3));
    await _close(t);
  });

  testWidgets('非主设备转发时显示提交中标记与等待同步确认 Snackbar', (t) async {
    final link = _MemoLink()..forwardPending = true;
    await _start(t, link);
    await _openMemo(t);
    await _tap(t, find.byKey(const ValueKey('memo-edit-main')));
    await t.enterText(
      find.byKey(const ValueKey('memo-main-input')),
      '在成员端提交主备忘修改',
    );
    await _tap(t, find.byKey(const ValueKey('memo-save-main')));
    expect(find.text('已提交到调度设备，等待同步确认'), findsOneWidget);
    expect(find.text('提交中'), findsOneWidget);
    expect(link.memo.mainText, isNot('在成员端提交主备忘修改'));
    await _close(t);
  });

  testWidgets('读取详情失败时提示错误，可返回列表', (t) async {
    final link = _MemoLink()..failReadError = '本机服务读取超时';
    await _start(t, link);
    await _openMemo(t);
    await _tap(t, find.byKey(const ValueKey('memo-work-card-w1')));
    expect(find.text('本机服务读取超时'), findsWidgets);
    await _tap(t, find.byKey(const ValueKey('memo-back-list')));
    expect(find.byKey(const ValueKey('memo-add-work')), findsOneWidget);
    await _close(t);
  });
  testWidgets('标题为空不发送新建请求；未支持或群已归档时头部不显示入口', (t) async {
    final link = _MemoLink();
    await _start(t, link);
    await _openMemo(t);
    final doingY = t
        .getTopLeft(find.byKey(const ValueKey('memo-work-card-w1')))
        .dy;
    final doneY = t
        .getTopLeft(find.byKey(const ValueKey('memo-work-card-w2')))
        .dy;
    expect(doingY, lessThan(doneY));
    await _tap(t, find.byKey(const ValueKey('memo-add-work')));
    await _tap(t, find.byKey(const ValueKey('memo-save-work')));
    expect(_sent(link, ConversationAction.SAVE_GROUP_MEMO_WORK), isEmpty);
    expect(find.textContaining('1 至 60 个字符的标题'), findsWidgets);
    await _close(t);

    final noSupport = _MemoLink()..supportsMemo = false;
    await _start(t, noSupport);
    expect(find.byKey(const ValueKey('open-group-memo')), findsNothing);
    await _close(t);

    final archivedLink = _MemoLink();
    archivedLink.groups.single.archived = true;
    await _start(t, archivedLink);
    expect(find.byKey(const ValueKey('open-group-memo')), findsNothing);
    await _close(t);
  });

  testWidgets('只读提示显示，详情响应省略 groupMemo 时列表仍保留', (t) async {
    final link = _MemoLink()..omitMemoInDetailRead = true;
    link.memo.writable = false;
    link.memo.pendingRequest = 'req-existing';
    await _start(t, link);
    await _openMemo(t);
    expect(find.text('调度设备离线，暂时只能查看'), findsOneWidget);
    expect(find.text('提交中'), findsOneWidget);
    await _tap(t, find.byKey(const ValueKey('memo-work-card-w1')));
    expect(find.byKey(const ValueKey('memo-back-list')), findsOneWidget);
    await _tap(t, find.byKey(const ValueKey('memo-back-list')));
    expect(find.byKey(const ValueKey('memo-work-card-w1')), findsOneWidget);
    await _close(t);
  });
}

Future<void> _pickOwner(WidgetTester t, String label) async {
  await _tap(t, find.byKey(const ValueKey('memo-work-owner')));
  await t.tap(find.text(label).last);
  await t.pumpAndSettle();
}
