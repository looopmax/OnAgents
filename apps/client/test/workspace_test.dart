import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/main.dart';
import 'package:onagents/settings/model_settings_page.dart';
import 'package:onagents/settings/settings_page.dart';
import 'package:onagents/workspace/agent_editor.dart';
import 'package:onagents/workspace/group_activity.dart';
import 'package:onagents/workspace/group_members.dart';
import 'package:onagents/workspace/thread.dart';
import 'package:onagents/workspace/workspace_page.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart'
    show DeviceDirectory, DeviceFacts;
import 'package:onagents_ui/onagents_ui.dart' show Avatar;

import 'fake_auth.dart';
import 'local_test.dart' show MemoryLink, fixture;

part 'group_member_scenarios.dart';

// Never load the developer's model provider or credentials in widget tests.
class _EmptyConfig extends Fake implements File {
  @override
  Future<bool> exists() async => false;
}

final class _PrivateFiles extends IOOverrides {
  @override
  File createFile(String path) => path.endsWith('model-provider.json')
      ? _EmptyConfig()
      : super.createFile(path);
}

ChatAgent _agent(String id, String name) => ChatAgent(
  id: id,
  revision: 1,
  member: Member(name: name, instructions: '整理对话'),
  role: '编辑',
  style: 'auto',
);

class _Directory implements DeviceDirectory {
  bool confirmRemoval = false;
  final inspections = <(String, String, String)>[];
  final removals = <(String, String, String, String)>[];
  @override
  Future<void> publish(
    String owner,
    String localId,
    String architecture,
  ) async {}
  @override
  Future<DeviceFacts> inspect(
    String owner,
    String id,
    String fingerprint,
  ) async {
    inspections.add((owner, id, fingerprint));
    return (
      system: 'Linux 6.8',
      architecture: 'x86_64',
      user: 'studio-user',
      hostname: '',
      addresses: ['192.0.2.4'],
    );
  }

  @override
  Future<bool> remove(
    String owner,
    String localId,
    String id,
    String fingerprint,
  ) async {
    removals.add((owner, localId, id, fingerprint));
    return confirmRemoval;
  }
}

class _ChatLink extends MemoryLink {
  _ChatLink() : super(fixture(null)) {
    snapshot
      ..device = DeviceProfile(name: '书房', platform: 'Linux')
      ..capabilities = HostCapabilities(
        deviceOnly: true,
        inference: true,
        modelManagement: true,
        conversations: true,
      )
      ..localModel = snapshot.model.deepCopy();
  }

  final agents = [_agent('one', '阿墨'), _agent('two', '小芽')];
  final groups = <ChatGroup>[];
  final drafts = <String, String>{};
  ChatResumeView? resume;
  bool paginate = false;
  final resumeChanges = <ResumeEdit>[];
  final messages = <String, List<ChatMessage>>{};
  ChatPreferences prefs = ChatPreferences();
  AccountDirectory directory = AccountDirectory(ready: true);
  final sent = <Command>[];
  final unread = <String, int>{};
  final reads = <ConversationCommand>[];
  final confirmed = <int>[];
  String last = '';
  String busyThread = '';
  ChatGoal? goal;
  GoalReview? review;
  int activeReply = 0;
  bool failSend = false;
  bool supportsControllers = false;
  bool supportsTransfer = false;
  GroupTransfer? transfer;
  FactBook? facts;
  TaskSyncPolicy? syncPolicy;
  TaskCopyReview? copies;
  final copyCommands = <ConversationCommand>[];
  bool loseReceipt = false;
  bool noCopies = false;
  final syncChanges = <ConversationCommand>[];
  final moves = <ConversationCommand>[];
  AgentToolApproval? approval;
  ConversationCommand? decision;
  bool supportsTools = false;
  final toolUpdates = <ConversationCommand>[];
  AgentToolPolicy toolPolicy = AgentToolPolicy(
    enabled: true,
    mode: AgentToolMode.AUTO,
  );
  ChatModelOptions? modelOptions;
  bool supportsVisibility = true;
  bool supportsSettings = true;
  final settingsCommands = <ConversationCommand>[];
  AgentSettingsState onRead = AgentSettingsState.SETTINGS_EDITABLE;
  AgentSettingsState onWrite = AgentSettingsState.SETTINGS_SAVED;
  AgentSettingsResult? latestSettings;
  final inspections = <InspectionAction>[];
  bool statusAllowed = false;
  int sharedFor = 0;
  String inspectionId = '';
  Completer<Reply>? nextRead;
  Future<ChatSearchResults> Function(ChatSearch)? search;
  final searches = <ChatSearch>[];

  @override
  Future<Reply> request(Command c) async {
    if (c.operation == Operation.INSPECT_HOST) {
      final op = c.inspection;
      expect(op.owner, 'test-user');
      expect(op.deviceId, 'owner');
      expect(op.hostId, 'studio');
      expect(c.hasConversation(), isFalse);
      inspections.add(op.action);
      final query = op.action == InspectionAction.REQUEST_HOST_STATUS;
      if (query) inspectionId = c.commandId;
      if (op.action == InspectionAction.SHARE_HOST_STATUS) sharedFor = 300;
      if (op.action == InspectionAction.STOP_SHARING_HOST_STATUS) sharedFor = 0;
      final state = inspectionId.isEmpty
          ? InspectionState.INSPECTION_NONE
          : query
          ? InspectionState.INSPECTION_PENDING
          : statusAllowed
          ? InspectionState.INSPECTION_READY
          : InspectionState.INSPECTION_DENIED;
      return Reply(
        version: protocolVersion,
        inspection: InspectionResult(
          deviceId: op.deviceId,
          shareSeconds: sharedFor,
          state: state,
          requestId: inspectionId,
          freshSeconds: 30,
          report: state == InspectionState.INSPECTION_READY
              ? HostReport(
                  defaultModel: 'sample-model',
                  acp: AcpService(
                    title: 'OnAgents Harness',
                    version: '0.6.0',
                    name: 'onagents-harness',
                    transport: 'stdio',
                    protocolVersion: 1,
                    textPrompt: true,
                    cancellation: true,
                    modelReady: true,
                  ),
                  apiDefault: true,
                  apiConfigured: true,
                  work: HostWork.WORK_GROUP,
                )
              : null,
        ),
      );
    }
    if (c.operation != Operation.CONVERSATION) return super.request(c);
    final cmd = c.conversation;
    final thread = cmd.thread;
    expect(cmd.owner, 'test-user');
    expect(c.commandId, hasLength(32));
    switch (cmd.action) {
      case ConversationAction.SAVE_AGENT_TOOL_POLICY:
        toolUpdates.add(cmd.deepCopy());
        toolPolicy = cmd.toolPolicy.deepCopy();
      case ConversationAction.DECIDE_AGENT_TOOL:
        decision = cmd.deepCopy();
        approval = null;
      case ConversationAction.UPDATE_CHAT_RESUME:
        final edit = cmd.resumeEdit;
        resumeChanges.add(edit.deepCopy());
        if (edit.operation == 'resolve') {
          final conflict = resume!.conflicts.single;
          expect(edit.revision, conflict.revision);
          drafts[thread] = conflict.choices
              .singleWhere((c) => c.version == edit.keep)
              .value;
          resume!.conflicts.clear();
        }

      case ConversationAction.SEARCH_CHAT:
        expect(cmd.thread, isEmpty);
        searches.add(cmd.search);
        return Reply(
          version: protocolVersion,
          conversation: ConversationView(
            supportsSearch: true,
            searchResults: await search!(cmd.search),
          ),
        );
      case ConversationAction.READ_CHAT:
        if (copies?.pending == true && thread.isEmpty) {
          final deleting =
              copyCommands.last.action == ConversationAction.DELETE_TASK_COPIES;
          if (deleting && !loseReceipt) syncPolicy!.revision++;
          copies = TaskCopyReview(
            requestId: copies!.requestId,
            sessions: noCopies ? 0 : 2,
            events: noCopies ? 0 : 18,
            deleted: deleting && !loseReceipt,
            reviewId: deleting || noCopies ? '' : 'c' * 32,
            recheckRequired: deleting && loseReceipt,
            error: deleting && loseReceipt ? '上次删除结果尚未确认' : '',
          );
        }
        if (nextRead != null) {
          final delayed = nextRead!;
          nextRead = null;
          return delayed.future;
        }
        if (thread.startsWith('group/')) {
          reads.add(cmd.deepCopy());
          if (cmd.visibleThrough > 0 &&
              cmd.visibleThrough == messages[thread]?.lastOrNull?.sequence) {
            confirmed.add(cmd.visibleThrough);
            unread.remove(thread);
          }
        }
        if (thread.isNotEmpty &&
            cmd.visibleThrough == 0 &&
            !cmd.hasResumeEdit()) {
          last = thread;
        }
      case ConversationAction.FETCH_AGENT_SETTINGS:
      case ConversationAction.UPDATE_AGENT_SETTINGS:
        expect(cmd.hasAgent(), isFalse);
        expect(thread, 'remote/editor');
        settingsCommands.add(cmd.deepCopy());
        final save = cmd.action == ConversationAction.UPDATE_AGENT_SETTINGS;
        expect(cmd.hasSettings(), save);
        final status = save ? onWrite : onRead;
        latestSettings = AgentSettingsResult(
          requestId: c.commandId,
          state: status,
          value: switch (status) {
            AgentSettingsState.SETTINGS_EDITABLE => AgentSettings(
              revision: 3,
              name: '纸鸢',
              style: 'auto',
            ),
            AgentSettingsState.SETTINGS_SAVED =>
              cmd.settings.deepCopy()..revision = 4,
            _ => null,
          },
        );
      case ConversationAction.SAVE_AGENT:
        expect(cmd.editTuning, modelOptions != null);
        final a = cmd.agent.deepCopy()..revision = cmd.agent.revision + 1;
        expect(thread, 'agent/${a.id}');
        final existing = agents.indexWhere((item) => item.id == a.id);
        if (existing < 0) {
          agents.add(a);
        } else {
          agents[existing] = a;
        }
      case ConversationAction.CHECK_TASK_COPIES:
      case ConversationAction.DELETE_TASK_COPIES:
        expect(cmd.thread, isEmpty);
        expect(cmd.target, isEmpty);
        expect(cmd.confirmTaskUpload, isFalse);
        expect(cmd.taskSync, syncPolicy);
        expect(cmd.taskSync.enabled, isFalse);
        expect(
          cmd.copyReviewId,
          cmd.action == ConversationAction.CHECK_TASK_COPIES
              ? ''
              : copies!.reviewId,
        );
        copyCommands.add(cmd.deepCopy());
        copies = TaskCopyReview(requestId: c.commandId, pending: true);
      case ConversationAction.SET_TASK_SYNC:
        expect(cmd.thread, isEmpty);
        expect(cmd.confirmTaskUpload, cmd.taskSync.enabled);
        expect(cmd.taskSync.binding, syncPolicy!.binding);
        expect(cmd.taskSync.revision, syncPolicy!.revision);
        syncChanges.add(cmd.deepCopy());
        syncPolicy = cmd.taskSync.deepCopy()
          ..revision = cmd.taskSync.revision + 1;
      case ConversationAction.TRANSFER_GROUP:
        moves.add(cmd.deepCopy());
        transfer = GroupTransfer(
          deviceId: cmd.target,
          revision: cmd.groupRevision,
          devices: 2,
          confirmed: 1,
        );
      case ConversationAction.SAVE_GROUP:
        groups.add(cmd.group.deepCopy()..revision = 1);
      case ConversationAction.SAVE_DRAFT:
        drafts[thread] = cmd.text;
      case ConversationAction.SAVE_PREFERENCES:
        prefs = cmd.preferences.deepCopy();
      case ConversationAction.SEND_CITATION:
        sent.add(c.deepCopy());
        expect(cmd.hasCitation(), isTrue);
        expect(cmd.text, isEmpty);
        expect(cmd.hasFactSelection(), isFalse);
        if (failSend) throw const HarnessUnavailable();
        messages[thread] = [
          ChatMessage(
            sequence: 64,
            text: '「引用 · 发送时摘录」\n检查撤销后是否还能使用群记忆',
            citationState: CitationState.CITED_CHANGED,
          ),
        ];
      case ConversationAction.SEND_CHAT:
        sent.add(c.deepCopy());
        if (failSend) throw const HarnessUnavailable();
        drafts.remove(thread);
        final rows = messages.putIfAbsent(thread, () => []);
        rows.add(
          ChatMessage(
            text: cmd.text,
            sequence: rows.length + 1,
            target: cmd.target,
          ),
        );
      default:
        throw StateError('unexpected operation');
    }
    final result = reply(thread);
    if (paginate) {
      final rows = result.conversation.messages
          .where((m) => cmd.before == 0 || m.sequence < cmd.before)
          .toList();
      result.conversation.hasMore = rows.length > 16;
      result.conversation.messages
        ..clear()
        ..addAll(rows.skip((rows.length - 16).clamp(0, rows.length)));
    }
    return result;
  }

  Reply reply(String thread) => Reply(
    version: protocolVersion,
    conversation: ConversationView(
      deviceOnly: true,
      thread: thread,
      agents: agents,
      groups: groups,
      messages: messages[thread],
      unread: unread.entries,
      groupTails: messages.entries
          .where((e) => e.key.startsWith('group/'))
          .map((e) => MapEntry(e.key, e.value.lastOrNull?.sequence ?? 0)),
      draft: drafts[thread],
      chatResume: resume,
      preferences: prefs,
      busyThread: busyThread,
      goal: thread == _shared ? goal : null,
      review: thread == _shared ? review : null,
      pending: thread == _shared ? activeReply : 0,
      lastThread: last,
      accountDirectory: directory,
      supportsSearch: search != null,
      supportsAgentTools: supportsTools,
      supportsToolApproval: supportsTools,
      toolPolicy: supportsTools ? toolPolicy : null,
      toolApproval: approval,
      modelOptions: modelOptions,
      supportsAccountVisibility: supportsVisibility,
      supportsGroupControllers: supportsControllers,
      supportsGroupTransfer: supportsTransfer,
      facts: thread == 'agent/one' ? facts : null,
      taskSync: syncPolicy,
      taskCopies: copies,
      transfer: thread == _shared ? transfer : null,
      supportsRemoteSettings: supportsSettings,
      remoteSettings: thread == 'remote/editor' ? latestSettings : null,
      remoteAgent: thread.startsWith('remote/')
          ? directory.devices
                .expand((device) => device.agents)
                .where((agent) => 'remote/${agent.id}' == thread)
                .firstOrNull
          : null,
    ).deepCopy(),
  );
}

final _input = find.byKey(const ValueKey('message-input'));
final _settings = find.byKey(const ValueKey('settings'));

Future<void> _start(
  WidgetTester t,
  _ChatLink link, {
  Size size = const Size(1320, 860),
  FakeAuth? auth,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(OnAgents(transport: link, auth: auth ?? FakeAuth()));
  await t.pumpAndSettle();
  expect(find.byType(WorkspacePage), findsOneWidget);
}

Future<void> _tap(WidgetTester t, Finder finder) async {
  await t.pump();
  await t.ensureVisible(finder);
  await t.pump();
  await t.tap(finder);
  await t.pumpAndSettle();
}

Future<void> _close(WidgetTester t) => t.pumpWidget(const SizedBox.shrink());

Future<void> _loadCompactCaptureFonts(WidgetTester t) async {
  final environment = Platform.environment;
  await t.runAsync(() async {
    for (final (family, key) in [
      ('Noto Sans CJK SC', 'OA_TEST_FONT'),
      ('PingFang SC', 'OA_TEST_FONT'),
      ('MaterialIcons', 'OA_TEST_MATERIAL_ICONS'),
      ('packages/lucide_icons_flutter/Lucide', 'OA_TEST_LUCIDE'),
    ]) {
      final path = environment[key];
      if (path == null || path.isEmpty) continue;
      await (FontLoader(
        family,
      )..addFont(File(path).readAsBytes().then(ByteData.sublistView))).load();
    }
  });
}

_ChatLink _withRemoteEditor({bool online = true}) => _ChatLink()
  ..last = 'remote/editor'
  ..directory = AccountDirectory(
    ready: true,
    devices: [
      AccountDevice(
        id: 'owner',
        hostId: 'studio',
        name: '工作室',
        online: online,
        agents: [AccountAgent(id: 'editor', deviceId: 'owner', name: '纸鸢')],
      ),
    ],
  );

const _shared = 'group/book';
_ChatLink _withSharedGroup({int count = 1}) {
  final link = _ChatLink()..last = _shared;
  link.directory.localDeviceId = 'home';
  link.groups.add(
    ChatGroup(
      id: 'book',
      name: '阅读小组',
      agentIds: ['one', 'two'],
      lead: 'one',
      homeDeviceId: 'home',
      revision: 1,
    ),
  );
  link.messages[_shared] = [for (int i = 1; i <= count; i++) _groupRow(i)];
  link.unread[_shared] = 1;
  return link;
}

ChatMessage _groupRow(int i) =>
    ChatMessage(sequence: i, text: '群内第 $i 条消息', name: '阿墨', author: 'one');

void main() {
  _groupMemberTests();
  testWidgets('workspace resize preserves active input and unsaved inspector', (
    t,
  ) async {
    final link = _ChatLink()..last = 'agent/one';
    await _start(t, link);
    await t.enterText(_input, '跨窗口草稿');
    final original = t.widget<TextField>(_input);
    for (final width in [1099.0, 794.0, 390.0, 795.0, 1100.0]) {
      t.view.physicalSize = Size(width, 740);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(_input).controller, same(original.controller));
      expect(original.controller!.text, '跨窗口草稿');
      expect(original.focusNode!.hasFocus, isTrue);
      expect(t.takeException(), isNull);
    }
    await _tap(t, find.byTooltip('智能体设置'));
    final field = find
        .descendant(
          of: find.byType(AgentEditor),
          matching: find.byType(TextField),
        )
        .first;
    await t.enterText(field, '未保存的职责');
    for (final width in [1099.0, 569.0, 390.0, 795.0, 1320.0]) {
      t.view.physicalSize = Size(width, 740);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(field).controller!.text, '未保存的职责');
      expect(
        t.getSize(find.byType(AgentEditor)).width,
        width < 570 ? width : 354,
      );
      expect(t.takeException(), isNull);
    }
    await _close(t);
  });
  testWidgets('协作目标在键盘高度变化时保留表单和底层会话', (t) async {
    final link = _withSharedGroup(count: 4);
    t.view.padding = const FakeViewPadding(top: 62, bottom: 34);
    t.view.viewPadding = const FakeViewPadding(top: 62, bottom: 34);
    await _start(t, link, size: const Size(402, 874));
    final thread = find.byType(ThreadPane);
    final original = t.getSize(thread);
    expect(original, const Size(402, 718));
    await _tap(t, find.byTooltip('提交目标'));
    final input = find.byKey(const ValueKey('goal-objective'));
    await t.enterText(input, '核对活动安排并汇总。');
    for (final inset in [
      44.0,
      350.0,
      680.0,
      744.0,
      780.0,
      820.0,
      350.0,
      -8.0,
      0.0,
    ]) {
      t.view.viewInsets = FakeViewPadding(bottom: inset);
      await t.pump();
      await t.pump(const Duration(milliseconds: 120));
      expect(t.takeException(), isNull, reason: 'inset $inset');
      expect(t.getSize(thread), original);
    }
    await t.pumpAndSettle();
    expect(t.widget<TextField>(input).controller!.text, '核对活动安排并汇总。');
    final button = find.byKey(const ValueKey('start-goal'));
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    expect(button.hitTestable(), findsOneWidget);
    await _tap(t, find.byTooltip('关闭').last);
    // The active conversation must still resize for its own keyboard.
    await t.tap(_input);
    t.view.viewInsets = const FakeViewPadding(bottom: 340);
    await t.pumpAndSettle();
    expect(t.getSize(thread).height, lessThan(original.height));
    expect(t.getBottomLeft(_input).dy, lessThanOrEqualTo(874 - 340));
    await _close(t);
  });
  testWidgets('闲置窗口跟随同账号选中会话，输入草稿时保持编辑位置', (t) async {
    final link = _ChatLink()
      ..last = 'agent/one'
      ..resume = ChatResumeView(selectionVersion: 'a:1', stateVersion: '1');
    await _start(t, link);
    link
      ..last = 'agent/two'
      ..resume = ChatResumeView(selectionVersion: 'b:1', stateVersion: '2');
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('agent/two')), findsOneWidget);
    await t.enterText(_input, '仍在这里写');
    link
      ..last = 'agent/one'
      ..resume = ChatResumeView(selectionVersion: 'b:2', stateVersion: '3');
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(_input).controller!.text, '仍在这里写');
    expect(link.drafts['agent/two'], '仍在这里写');
    expect(link.resumeChanges.where((e) => e.operation == 'select'), isEmpty);
    await _close(t);
  });
  testWidgets('恢复群内对应消息后，再记录用户手动滚动的位置', (t) async {
    final link = _withSharedGroup(count: 32)
      ..paginate = true
      ..resume = ChatResumeView(anchor: 7);
    await _start(t, link, size: const Size(860, 640));
    final list = find
        .descendant(
          of: find.byType(ThreadPane),
          matching: find.byType(ListView),
        )
        .first;
    final original = find.textContaining('群内第 7 条消息', findRichText: true);
    expect(original, findsOneWidget);
    expect(t.getRect(original).overlaps(t.getRect(list)), isTrue);
    expect(link.confirmed, isEmpty);
    expect(link.resumeChanges.where((e) => e.operation == 'position'), isEmpty);
    await t.drag(list, const Offset(0, -270));
    await t.pumpAndSettle();
    await t.pump(const Duration(milliseconds: 300));
    expect(
      link.resumeChanges.where((e) => e.operation == 'position').last.message,
      greaterThan(7),
    );
    await _close(t);
  });
  testWidgets('草稿冲突关闭后保留两版，明确确认仅合并不发送', (t) async {
    const thread = 'agent/one';
    final link = _ChatLink()
      ..last = thread
      ..drafts[thread] = '书房草稿甲'
      ..resume = ChatResumeView(
        draftsEnabled: true,
        draftBase: 'a:1',
        conflicts: [
          ResumeConflict(
            kind: 'draft',
            revision: 'a:1,b:1',
            choices: [
              ResumeChoice(version: 'a:1', device: 'a', value: '书房草稿甲'),
              ResumeChoice(version: 'b:1', device: 'b', value: '手机草稿乙'),
            ],
          ),
        ],
      );
    await _start(t, link);
    final compare = find.text('选择要保留的草稿 · 2 个版本');
    await _tap(t, compare);
    await _tap(t, find.text('手机草稿乙'));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(compare, findsOneWidget);
    expect(link.resumeChanges.where((e) => e.operation == 'resolve'), isEmpty);
    expect(link.drafts[thread], '书房草稿甲');
    await _tap(t, compare);
    await _tap(t, find.text('手机草稿乙'));
    await _tap(t, find.text('保留选中版本'));
    expect(compare, findsNothing);
    expect(
      link.resumeChanges.where((e) => e.operation == 'resolve').single.keep,
      'b:1',
    );
    expect(t.widget<TextField>(_input).controller!.text, '手机草稿乙');
    expect(link.sent, isEmpty);
  });
  testWidgets(
    'search drops an older request and clears an open source on revocation',
    (t) async {
      final delayed = Completer<ChatSearchResults>();
      ChatSearchResults matches(String value) => ChatSearchResults(
        hits: [
          ChatSearchHit(
            thread: 'remote/editor',
            title: '纸鸢',
            deviceId: 'owner',
            message: ChatMessage(
              sequence: 35,
              text: value,
              author: 'remote/editor',
              name: '纸鸢',
            ),
          ),
        ],
      );
      final link = _withRemoteEditor()
        ..search = (q) async => q.text == '旧' ? delayed.future : matches('新结果');
      await _start(t, link);
      await _tap(t, find.byTooltip('搜索聊天记录'));
      final field = find.byKey(const ValueKey('chat-search-input'));
      await t.enterText(field, '旧');
      await t.pump();
      await t.tap(find.byTooltip('查找消息'));
      await t.pump();
      await t.enterText(field, '新');
      await _tap(t, find.byTooltip('查找消息'));
      delayed.complete(matches('旧结果'));
      await t.pumpAndSettle();
      expect(find.text('旧结果'), findsNothing);
      await _tap(t, find.byKey(const ValueKey('search-hit-35')));
      expect(find.text('新结果', findRichText: true), findsOneWidget);
      link.directory.devices.clear();
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(find.text('新结果', findRichText: true), findsNothing);
      expect(find.text('打开对话'), findsNothing);
      await _close(t);
    },
  );
  for (final size in [
    const Size(320, 640),
    const Size(568, 320),
    const Size(1290, 840),
  ]) {
    testWidgets(
      'search scopes a preview and leaves the chat untouched on $size',
      (t) async {
        final link = _ChatLink()
          ..last = 'agent/one'
          ..search = (q) async => ChatSearchResults(
            hits: [
              ChatSearchHit(
                thread: 'agent/two',
                title: '小芽',
                deviceId: 'local',
                related: true,
                truncated: q.source == 0,
                message: ChatMessage(
                  sequence: 29,
                  created: DateTime.now().millisecondsSinceEpoch ~/ 1000,
                  author: 'two',
                  name: '小芽',
                  text: q.source == 0 ? '周五发布…' : '周五发布本月书单。',
                ),
              ),
            ],
          );
        await _start(t, link, size: size);
        if (size.width < 795) await _tap(t, find.byTooltip('打开导航'));
        await _tap(t, find.byKey(const ValueKey('open-chat-search')));
        await _tap(t, find.byKey(const ValueKey('chat-search-filters')));
        await _tap(t, find.byKey(const ValueKey('search-time-0')));
        await _tap(t, find.text('近 7 天').last);
        await _tap(t, find.byKey(const ValueKey('search-device-')));
        await _tap(t, find.text('本机 · 书房').last);
        await t.enterText(
          find.byKey(const ValueKey('chat-search-input')),
          '哪天发版',
        );
        await _tap(t, find.byTooltip('查找消息'));
        expect(link.searches.single.text, '哪天发版');
        expect(link.searches.single.hasAuthor(), isFalse);
        expect(link.searches.single.deviceId, 'local');
        expect(link.searches.single.since, greaterThan(0));
        await _tap(t, find.byKey(const ValueKey('search-hit-29')));
        expect(link.searches.last.source, 29);
        expect(link.searches.last.thread, 'agent/two');
        expect(find.text('周五发布本月书单。', findRichText: true), findsOneWidget);
        expect(link.last, 'agent/one');
        expect(link.sent, isEmpty);
        await _tap(t, find.text('打开对话'));
        expect(link.last, 'agent/two');
        expect(t.takeException(), isNull);
        await _close(t);
      },
    );
    testWidgets(
      'citation preview binds source and recipient and keeps the draft on $size',
      (t) async {
        final link = _ChatLink()
          ..last = 'agent/one'
          ..facts = FactBook(
            revision: 1,
            recipient: TaskRecipient(
              binding: 'f' * 64,
              label: '已配置的模型',
              external: true,
            ),
          )
          ..search = (q) async => ChatSearchResults(
            hits: [
              ChatSearchHit(
                thread: 'agent/two',
                title: '小芽',
                deviceId: 'local',
                message: ChatMessage(
                  sequence: 8,
                  author: 'two',
                  name: '小芽',
                  text: '检查撤销后是否还能使用群记忆',
                ),
                citationText: q.source == 0
                    ? ''
                    : '「引用 · 发送时摘录」\n检查撤销后是否还能使用群记忆',
                citationStamp: q.source == 0 ? null : List.filled(32, 6),
              ),
            ],
          );
        link.drafts[link.last] = '未写完的本地草稿';
        await _start(t, link, size: size);
        if (size.width < 795) await _tap(t, find.byTooltip('打开导航'));
        await _tap(t, find.byKey(const ValueKey('open-chat-search')));
        await t.enterText(
          find.byKey(const ValueKey('chat-search-input')),
          '群记忆',
        );
        await _tap(t, find.byTooltip('查找消息'));
        await _tap(t, find.byKey(const ValueKey('search-hit-8')));
        await _tap(t, find.byKey(const ValueKey('review-citation')));
        expect(find.textContaining('引用到「阿墨'), findsOneWidget);
        expect(find.textContaining('外部模型接口'), findsOneWidget);
        expect(
          find.textContaining('发送时摘录', findRichText: true),
          findsOneWidget,
        );
        await _tap(t, find.text('返回原文'));
        expect(link.sent, isEmpty);
        await _tap(t, find.byKey(const ValueKey('review-citation')));
        link.failSend = true;
        await _tap(t, find.byKey(const ValueKey('send-citation')));
        expect(find.textContaining('服务未确认发送结果'), findsOneWidget);
        expect(
          link.sent.single.conversation.citation.source,
          link.searches.last,
        );
        expect(link.sent.single.conversation.citation.recipient, 'f' * 64);
        expect(link.sent.single.conversation.thread, 'agent/one');
        link.failSend = false;
        await _tap(t, find.byKey(const ValueKey('send-citation')));
        expect(link.sent.length, 2);
        expect(link.sent.first.commandId, link.sent.last.commandId);
        expect(link.drafts[link.last], '未写完的本地草稿');
        expect(find.textContaining('原文已修改'), findsOneWidget);
        expect(t.takeException(), isNull);
        await _close(t);
      },
    );
    testWidgets(
      'private facts are previewed once and scoped to the active agent on $size',
      (t) async {
        final link = _ChatLink()
          ..facts = FactBook(
            revision: 3,
            recipient: TaskRecipient(
              binding: 'f' * 64,
              label: 'https://model.example.test',
              external: true,
            ),
            entries: List.generate(
              4,
              (i) => SavedFact(
                id: 10 + i,
                source: 1 + i,
                sourceCreated: 100,
                title: '排版要求 $i',
                text: '只在选择后使用的内容 $i',
              ),
            ),
          );
        await _start(t, link, size: size);
        await _tap(t, find.byTooltip('更多会话操作'));
        expect(find.text('本机文件与工具'), findsNothing);
        await _tap(t, find.byKey(const ValueKey('private-facts')));
        expect(find.textContaining('model.example.test'), findsOneWidget);
        for (final id in [10, 11, 12]) {
          await _tap(t, find.byKey(ValueKey('pick-fact-$id')));
        }
        expect(
          t
              .widget<Checkbox>(find.byKey(const ValueKey('pick-fact-13')))
              .onChanged,
          isNull,
        );
        await _tap(t, find.text('本次使用 3 条'));
        expect(find.byTooltip('清空本次记忆'), findsOneWidget);
        await t.enterText(_input, '简短回复');
        await t.pumpAndSettle();
        await _tap(t, find.byTooltip('发送消息'));
        expect(link.sent.single.conversation.factSelection.ids, [10, 11, 12]);
        expect(link.sent.single.conversation.factSelection.recipient, 'f' * 64);
        expect(link.sent.single.conversation.text, '简短回复');
        expect(find.byTooltip('清空本次记忆'), findsNothing);
        await t.enterText(_input, '下一条消息');
        await t.pumpAndSettle();
        await _tap(t, find.byTooltip('发送消息'));
        expect(link.sent.last.conversation.hasFactSelection(), isFalse);
        expect(t.takeException(), isNull);
        await _close(t);
      },
    );
  }
  testWidgets(
    'switching members drops private selections and preserves just the plain draft',
    (t) async {
      final link = _ChatLink()
        ..facts = FactBook(
          revision: 2,
          recipient: TaskRecipient(binding: 'f' * 64, label: '本机模型'),
          entries: [SavedFact(id: 7, source: 5, title: '偏好', text: '不要写入草稿')],
        );
      await _start(t, link);
      await _tap(t, find.byTooltip('更多会话操作'));
      await _tap(t, find.byKey(const ValueKey('private-facts')));
      await _tap(t, find.byKey(const ValueKey('pick-fact-7')));
      await _tap(t, find.text('本次使用 1 条'));
      await t.enterText(_input, '尚未发出的草稿');
      await t.pumpAndSettle();
      await _tap(t, find.text('小芽').first);
      expect(find.byKey(const ValueKey('private-facts')), findsNothing);
      expect(find.byTooltip('清空本次记忆'), findsNothing);
      expect(link.drafts['agent/one'], '尚未发出的草稿');
      await _tap(t, find.text('阿墨').first);
      expect(find.byTooltip('清空本次记忆'), findsNothing);
      expect(t.takeException(), isNull);
      await _close(t);
    },
  );

  testWidgets('a relayed group reply uses the local Agent portrait', (t) async {
    final link = _withSharedGroup(count: 2);
    link.agents.first.member.avatar = 2;
    link.messages[_shared]!.first.avatar = 4;
    link.messages[_shared]!.last
      ..avatar = 3
      ..author = 'removed'
      ..name = '已移除的成员';
    await _start(t, link);
    final portraits = find.descendant(
      of: find.byType(ThreadPane),
      matching: find.byType(Avatar),
    );
    expect(t.widgetList<Avatar>(portraits).map((a) => a.style), [2, 3]);
    expect(t.takeException(), isNull);
    await _close(t);
  });

  testWidgets(
    'group receipts wait for a visible foreground page and do not repeat on refresh',
    (t) async {
      final link = _withSharedGroup();
      await _start(t, link);
      expect(link.reads.first.hasVisibleThrough(), isTrue);
      expect(link.reads.first.visibleThrough, 0);
      expect(link.confirmed, [1]);
      await _tap(t, _settings);
      link.messages[_shared]!.add(_groupRow(2));
      link.unread[_shared] = 1;
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(link.confirmed, [1], reason: 'settings obscures the conversation');
      await _tap(t, find.text('返回应用'));
      expect(link.confirmed, [1, 2]);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      link.messages[_shared]!.add(_groupRow(3));
      link.unread[_shared] = 1;
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(link.confirmed, [1, 2]);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 4));
      expect(link.confirmed, [1, 2, 3]);
      expect(t.takeException(), isNull);
      await _close(t);
    },
  );

  testWidgets('remote read without a badge still refreshes a selected group', (
    t,
  ) async {
    final link = _withSharedGroup();
    await _start(t, link);
    link.messages[_shared]!.add(_groupRow(2));
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(
      find.textContaining('群内第 2 条消息', findRichText: true),
      findsOneWidget,
    );
    expect(link.confirmed, [1, 2]);
    expect(link.unread, isEmpty);
    await _close(t);
  });

  testWidgets('mobile navigation covers the group until the drawer closes', (
    t,
  ) async {
    final link = _withSharedGroup();
    await _start(t, link, size: const Size(390, 740));
    expect(link.confirmed, [1]);
    await _tap(t, find.byTooltip('打开导航'));
    link.messages[_shared]!.add(_groupRow(2));
    link.unread[_shared] = 1;
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(link.confirmed, [1]);
    await t.tapAt(const Offset(354, 218));
    await t.pumpAndSettle();
    expect(link.confirmed, [1, 2]);
    expect(t.takeException(), isNull);
    await _close(t);
  });

  for (final width in [390.0, 1280.0]) {
    testWidgets(
      'group history at width $width keeps newer posts unread until the user returns to the end',
      (t) async {
        final link = _withSharedGroup(count: 14);
        await _start(t, link, size: Size(width, 640));
        expect(link.confirmed, [14]);
        final scroll = find
            .descendant(
              of: find.byType(ThreadPane),
              matching: find.byType(ListView),
            )
            .first;
        await t.drag(scroll, const Offset(0, 360));
        await t.pumpAndSettle();
        link.messages[_shared]!.add(_groupRow(15));
        link.unread[_shared] = 1;
        await t.pump(const Duration(seconds: 4));
        await t.pumpAndSettle();
        expect(link.confirmed, [14]);
        expect(link.unread[_shared], 1);
        await _tap(t, find.text('1 条新消息'));
        expect(link.confirmed, [14, 15]);
        expect(find.text('1 条新消息'), findsNothing);
        expect(t.takeException(), isNull);
        await _close(t);
      },
    );
  }

  testWidgets(
    'group session, draft and reading anchor survive window resizing',
    (t) async {
      final link = _withSharedGroup(count: 14);
      await _start(t, link, size: const Size(1320, 860));
      expect(link.confirmed, [14]);

      final list = find
          .descendant(
            of: find.byType(ThreadPane),
            matching: find.byType(ListView),
          )
          .first;
      await t.drag(list, const Offset(0, 360));
      await t.pumpAndSettle();
      final visibleRows = t
          .widgetList<SelectableText>(
            find.descendant(
              of: find.byType(ThreadPane),
              matching: find.byType(SelectableText),
            ),
          )
          .map((row) => row.textSpan?.toPlainText())
          .whereType<String>()
          .where((text) => text.startsWith('群内第 '))
          .toList();
      expect(visibleRows, isNotEmpty);
      final anchorText = visibleRows.first;
      final anchor = find.text(anchorText, findRichText: true);
      expect(anchor, findsOneWidget);

      void expectAnchorVisible() {
        expect(t.getRect(anchor).overlaps(t.getRect(list)), isTrue);
      }

      expectAnchorVisible();

      await t.enterText(_input, '尺寸变化期间保留的群聊草稿');
      link.messages[_shared]!.add(_groupRow(15));
      link.unread[_shared] = 1;
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(link.confirmed, [14]);
      expect(link.last, _shared);
      expect(find.text('1 条新消息'), findsOneWidget);
      expect(anchor, findsOneWidget);
      expectAnchorVisible();

      t.view.physicalSize = const Size(520, 780);
      t.view.viewInsets = const FakeViewPadding(bottom: 280);
      await t.pumpAndSettle();
      expect(find.text('阅读小组'), findsWidgets);
      expect(t.widget<TextField>(_input).controller!.text, '尺寸变化期间保留的群聊草稿');
      expect(anchor, findsOneWidget);
      expectAnchorVisible();
      expect(find.text('1 条新消息'), findsOneWidget);

      await _tap(t, find.byTooltip('打开导航'));
      await _tap(t, find.byKey(const ValueKey('group-book')));
      expect(find.text('阅读小组'), findsWidgets);
      expect(t.widget<TextField>(_input).controller!.text, '尺寸变化期间保留的群聊草稿');
      expect(link.last, _shared);
      expectAnchorVisible();

      t.view.physicalSize = const Size(1320, 860);
      t.view.viewInsets = FakeViewPadding.zero;
      await t.pumpAndSettle();
      expect(anchor, findsOneWidget);
      expectAnchorVisible();
      expect(t.widget<TextField>(_input).controller!.text, '尺寸变化期间保留的群聊草稿');
      expect(find.text('1 条新消息'), findsOneWidget);
      expect(link.confirmed, [14]);
      expect(link.last, _shared);
      expect(t.takeException(), isNull);
      await _close(t);
    },
  );

  final remoteName = find.byKey(const ValueKey('remote-agent-name'));
  final permission = find.byKey(const ValueKey('allow-remote-settings'));
  final settings = find.byTooltip('智能体设置');
  final query = find.byKey(const ValueKey('query-host-status'));
  final shareStatus = find.byKey(const ValueKey('share-host-status'));

  testWidgets('手机首屏展示两台设备的管理与改名入口，窄屏保留操作', (t) async {
    final link = _withRemoteEditor();
    link.snapshot.device = DeviceProfile(
      name: '随身手机',
      platform: 'iOS',
      architecture: 'aarch64',
    );
    link.snapshot.capabilities
      ..inference = false
      ..accountLink = true
      ..harnessManagement = true
      ..deviceNaming = true
      ..hostInspection = true;
    final first = 'a' * 64;
    final second = 'b' * 64;
    link.directory.localDeviceId = 'phone';
    link.directory.devices.first
      ..hostId = first
      ..name = '书房 Mac'
      ..platform = 'macOS';
    link.directory.devices.add(
      AccountDevice(
        id: 'laptop',
        hostId: second,
        name: '工作室 Mac',
        platform: 'macOS',
        online: true,
      ),
    );
    await _start(t, link, size: const Size(390, 780));
    await _tap(t, find.byTooltip('打开导航'));
    await _tap(t, _settings);
    await _tap(t, find.text('设备与 Harness').first);
    expect(find.text('随身手机'), findsOneWidget);
    expect(find.text('iOS · aarch64'), findsOneWidget);
    expect(find.text('已同步'), findsOneWidget);
    expect(find.textContaining('仅用于控制'), findsOneWidget);
    expect(find.byKey(const ValueKey('local-harnesses')), findsNothing);
    expect(find.text('服务操作'), findsNothing);
    expect(find.text('停止本机服务'), findsNothing);
    expect(find.text('停止本机控制端'), findsOneWidget);
    for (final id in [first, second]) {
      final row = find.byKey(ValueKey('settings-host-$id'));
      final manage = find.byKey(ValueKey('manage-host-$id'));
      final rename = find.descendant(
        of: row,
        matching: find.byTooltip('修改设备名称'),
      );
      expect(manage.hitTestable(), findsOneWidget);
      expect(rename.hitTestable(), findsOneWidget);
      expect(t.getCenter(manage).dy, t.getCenter(rename).dy);
      expect(t.getSize(row).height, lessThan(86));
      expect(t.getSize(manage).shortestSide, greaterThanOrEqualTo(44));
    }
    link.directory.devices.last.name = '书房 Mac';
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(find.text('书房 Mac · owner'), findsOneWidget);
    expect(find.text('书房 Mac · laptop'), findsOneWidget);
    t.view.physicalSize = const Size(320, 568);
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(ValueKey('manage-host-$second')));
    await t.pumpAndSettle();
    expect(
      find.byKey(ValueKey('manage-host-$second')).hitTestable(),
      findsOneWidget,
    );
    await _tap(t, find.text('停止本机控制端'));
    expect(find.text('停止本机控制端？'), findsOneWidget);
    expect(find.textContaining('远程 Mac 的服务不会被关闭'), findsOneWidget);
    await _tap(
      t,
      find.descendant(
        of: find.byType(Dialog).last,
        matching: find.byTooltip('关闭'),
      ),
    );
    expect(find.text('停止本机控制端？'), findsNothing);
    expect(find.byKey(ValueKey('manage-host-$second')), findsOneWidget);
    expect(link.inspections, isEmpty);
    expect(t.takeException(), isNull);
    await _close(t);
  });

  testWidgets('设备详情与删除，取消保留设备，确认后旧目录不会恢复设备', (t) async {
    final link = _withRemoteEditor()..directory.localDeviceId = 'home';
    final directory = _Directory();
    final session = LocalSession(link, requireDeviceOnly: true);
    try {
      t.view.physicalSize = const Size(1320, 860);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await session.connect();
      final auth = FakeAuth();
      addTearDown(auth.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: WorkspacePage(
            session: session,
            account: auth.account!,
            directory: directory,
            onSignOut: auth.signOut,
          ),
        ),
      );
      await t.pumpAndSettle();
      final state = t.widget<ThreadPane>(find.byType(ThreadPane)).state;
      final row = find.byKey(const ValueKey('settings-host-studio'));
      await _tap(t, _settings);
      await _tap(t, find.text('设备与 Harness').first);
      await _tap(t, row);
      expect(directory.inspections, [('test-user', 'owner', 'studio')]);
      for (final text in [
        'Linux 6.8 · x86_64',
        '192.0.2.4',
        'studio-user',
        '@tester',
      ]) {
        expect(find.text(text), findsOneWidget);
      }
      await _tap(t, find.text('删除设备'));
      await _tap(t, find.text('取消'));
      expect(directory.removals, isEmpty);
      expect(state.accountDevices.single.id, 'owner');
      await _tap(t, find.text('删除设备'));
      await _tap(t, find.text('确认删除'));
      expect(directory.removals, [('test-user', 'home', 'owner', 'studio')]);
      expect(find.textContaining('删除未确认'), findsOneWidget);
      expect(state.accountDevices.single.id, 'owner');
      directory.confirmRemoval = true;
      await _tap(t, find.text('删除设备'));
      await _tap(t, find.text('确认删除'));
      expect(directory.removals, hasLength(2));
      expect(row, findsNothing);
      expect(state.accountDevices, isEmpty);
      // Replay the stale device alongside a new one to prove the refresh ran.
      link.directory.devices.add(
        AccountDevice(id: 'other', hostId: 'office', name: '办公室'),
      );
      await state.refreshDirectory();
      await t.pumpAndSettle();
      expect(link.directory.devices.length, 2);
      expect(state.accountDevices.single.id, 'other');
      expect(row, findsNothing);
      expect(
        find.byKey(const ValueKey('settings-host-office')),
        findsOneWidget,
      );
    } finally {
      await _close(t);
      session.dispose();
    }
  });

  Future<void> openStatus(
    WidgetTester t,
    _ChatLink link, {
    bool phone = false,
  }) async {
    link.snapshot.capabilities.hostInspection = true;
    await _start(
      t,
      link,
      size: phone ? const Size(390, 780) : const Size(1320, 860),
    );
    if (phone) await _tap(t, find.byTooltip('打开导航'));
    await _tap(t, _settings);
    await _tap(t, find.text('设备与 Harness').first);
    await _tap(t, find.byKey(const ValueKey('settings-host-studio')));
    expect(find.text('设备运行状态'), findsOneWidget);
    expect(link.inspections, [InspectionAction.CHECK_HOST_STATUS]);
  }

  testWidgets(
    'Host inspection is on demand with no automatic polling after a sample',
    (t) async {
      final link = _withRemoteEditor();
      await openStatus(t, link);
      expect(find.text('默认模型'), findsNothing);
      await _tap(t, query);
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(find.textContaining('对方未授权'), findsOneWidget);
      expect(find.text('sample-model'), findsNothing);
      expect(find.textContaining('onagents-harness'), findsNothing);
      link.statusAllowed = true;
      await _tap(t, query);
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(find.text('sample-model'), findsOneWidget);
      expect(find.textContaining('onagents-harness'), findsOneWidget);
      expect(find.text('群聊回复'), findsOneWidget);
      expect(
        link.inspections.where(
          (a) => a == InspectionAction.REQUEST_HOST_STATUS,
        ),
        hasLength(2),
      );
      final count = link.inspections.length;
      await t.pump(const Duration(seconds: 31));
      await t.pumpAndSettle();
      expect(find.text('sample-model'), findsNothing);
      expect(find.textContaining('onagents-harness'), findsNothing);
      expect(find.textContaining('状态已过期'), findsOneWidget);
      expect(link.inspections, hasLength(count));
      expect(link.last, 'remote/editor');
      expect(link.sent, isEmpty);
      await _close(t);
    },
  );

  testWidgets(
    'sharing is separate from requesting and can be revoked while disconnected',
    (t) async {
      final link = _withRemoteEditor();
      await openStatus(t, link);
      await _tap(t, shareStatus);
      expect(find.text('共享本机状态？'), findsOneWidget);
      expect(link.sharedFor, 0);
      await _tap(t, find.byTooltip('关闭').last);
      expect(link.sharedFor, 0);
      await _tap(t, shareStatus);
      await _tap(t, find.text('允许查看 5 分钟'));
      expect(link.sharedFor, 300);
      expect(find.textContaining('已授权至'), findsOneWidget);
      link.directory
        ..ready = false
        ..syncPaused = true;
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(t.widget<TextButton>(query).onPressed, isNull);
      await _tap(t, find.text('停止共享'));
      expect(link.sharedFor, 0);
      expect(link.inspections, [
        InspectionAction.CHECK_HOST_STATUS,
        InspectionAction.SHARE_HOST_STATUS,
        InspectionAction.STOP_SHARING_HOST_STATUS,
      ]);
      expect(t.widget<OutlinedButton>(shareStatus).onPressed, isNull);
      await _close(t);
    },
  );

  testWidgets(
    'controller requests a report but cannot share and drops it when identity changes',
    (t) async {
      final link = _withRemoteEditor()..statusAllowed = true;
      link.snapshot.capabilities
        ..inference = false
        ..accountLink = true;
      await openStatus(t, link, phone: true);
      expect(shareStatus, findsNothing);
      await _tap(t, query);
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(find.text('sample-model'), findsOneWidget);
      link.directory.devices.single.hostId = 'replaced-identity';
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(find.text('sample-model'), findsNothing);
      expect(t.widget<TextButton>(query).onPressed, isNull);
      expect(t.takeException(), isNull);
      await _close(t);
    },
  );

  testWidgets(
    'editing is opt-in, cleared by hiding and never silently restored',
    (t) async {
      final link = _ChatLink();
      await _start(t, link);
      await _tap(t, settings);
      expect(t.widget<SwitchListTile>(permission).value, isFalse);
      await _tap(t, permission);
      await _tap(t, find.text('保存'));
      expect(link.agents.first.allowRemoteSettings, isTrue);
      expect(link.agents.last.hasAllowRemoteSettings(), isFalse);
      await _tap(t, settings);
      final visibility = find.byKey(const ValueKey('account-visibility'));
      await _tap(t, visibility);
      expect(t.widget<SwitchListTile>(permission).onChanged, isNull);
      await _tap(t, visibility);
      expect(t.widget<SwitchListTile>(permission).value, isFalse);
      await _tap(t, find.text('保存'));
      expect(link.agents.first.allowRemoteSettings, isFalse);
      await _close(t);
    },
  );

  testWidgets('a change from a peer is shown without clobbering a local edit', (
    t,
  ) async {
    final link = _ChatLink();
    await _start(t, link);
    await _tap(t, settings);
    await _tap(t, permission);
    link.agents.first
      ..revision = 2
      ..member.name = '新名字';
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(find.textContaining('设置已更新'), findsOneWidget);
    expect(
      t.widget<FilledButton>(find.widgetWithText(FilledButton, '保存')).onPressed,
      isNull,
    );
    expect(t.widget<SwitchListTile>(permission).value, isTrue);
    await _tap(t, find.byTooltip('关闭侧栏'));
    await _tap(t, find.text('放弃修改'));
    await _tap(t, settings);
    expect(
      find.descendant(of: find.byType(AgentEditor), matching: find.text('新名字')),
      findsOneWidget,
    );
    await _close(t);
  });

  for (final size in [const Size(1320, 860), const Size(390, 780)]) {
    testWidgets('remote editing only sends name, style and revision at $size', (
      t,
    ) async {
      final link = _withRemoteEditor();
      await _start(t, link, size: size);
      await t.enterText(_input, '聊天草稿');
      await t.pump(const Duration(seconds: 1));
      await _tap(t, settings);
      expect(
        link.settingsCommands.single.action,
        ConversationAction.FETCH_AGENT_SETTINGS,
      );
      expect(find.text('行为指令'), findsNothing);
      expect(find.text('使用模型'), findsNothing);
      expect(permission, findsNothing);
      expect(t.widget<TextField>(remoteName).controller!.text, '纸鸢');
      await t.enterText(remoteName, '  小满  ');
      await _tap(t, find.byKey(const ValueKey('remote-agent-style')));
      await _tap(t, find.text('详细').last);
      await _tap(t, find.text('保存修改'));
      expect(
        link.settingsCommands.last.settings,
        AgentSettings(revision: 3, name: '小满', style: 'detailed'),
      );
      expect(link.settingsCommands, hasLength(2));
      expect(find.textContaining('已在 工作室 上保存'), findsOneWidget);
      await _tap(t, find.byTooltip('关闭侧栏'));
      expect(link.drafts['remote/editor'], '聊天草稿');
      expect(link.sent, isEmpty);
      expect(t.takeException(), isNull);
      await _close(t);
    });
  }

  testWidgets('stale remote write stays visible until an explicit reload', (
    t,
  ) async {
    final link = _withRemoteEditor()
      ..onWrite = AgentSettingsState.SETTINGS_CONFLICT;
    await _start(t, link);
    await _tap(t, settings);
    await t.enterText(remoteName, '准备中的名字');
    await _tap(t, find.text('保存修改'));
    expect(find.textContaining('尚未保存'), findsOneWidget);
    expect(t.widget<TextField>(remoteName).controller!.text, '准备中的名字');
    expect(t.widget<TextField>(remoteName).readOnly, isTrue);
    await _tap(t, find.text('重新读取'));
    await _tap(t, find.byTooltip('关闭'));
    expect(link.settingsCommands, hasLength(2));
    await _tap(t, find.text('重新读取'));
    await _tap(t, find.text('重新读取').last);
    expect(link.settingsCommands, hasLength(3));
    expect(t.widget<TextField>(remoteName).controller!.text, '纸鸢');
    await _close(t);
  });

  testWidgets('offline and unsupported profiles never trigger requests', (
    t,
  ) async {
    final link = _withRemoteEditor(online: false);
    await _start(t, link);
    await _tap(t, settings);
    expect(find.textContaining('所属设备未连接'), findsOneWidget);
    expect(remoteName, findsNothing);
    expect(link.settingsCommands, isEmpty);
    await _tap(t, find.byTooltip('关闭侧栏'));
    link.supportsSettings = false;
    link.directory.devices.single.online = true;
    await _tap(t, find.byKey(const ValueKey('agent-one')));
    await _tap(t, settings);
    expect(permission, findsNothing);
    await _tap(t, find.byTooltip('关闭侧栏'));
    await _tap(t, find.byKey(const ValueKey('account-agent-editor')));
    await _tap(t, settings);
    expect(find.textContaining('当前设备版本仅支持'), findsOneWidget);
    expect(link.settingsCommands, isEmpty);
    await _close(t);
  });

  testWidgets('expired grants and reconnects require a fresh explicit read', (
    t,
  ) async {
    final link = _withRemoteEditor();
    await _start(t, link);
    await _tap(t, settings);
    await t.enterText(remoteName, '待核对');
    await t.pump(const Duration(minutes: 5));
    await t.pumpAndSettle();
    expect(find.textContaining('编辑授权已过期'), findsOneWidget);
    expect(t.widget<TextField>(remoteName).readOnly, isTrue);
    expect(t.widget<TextField>(remoteName).controller!.text, '待核对');
    await _tap(t, find.text('重新读取'));
    await _tap(t, find.text('重新读取').last);
    expect(t.widget<TextField>(remoteName).readOnly, isFalse);
    await t.enterText(remoteName, '重连前输入');
    link.directory.ready = false;
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(remoteName).readOnly, isTrue);
    link.directory.ready = true;
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(find.textContaining('连接已恢复，请重新读取设置'), findsOneWidget);
    expect(t.widget<TextField>(remoteName).controller!.text, '重连前输入');
    expect(t.widget<TextField>(remoteName).readOnly, isTrue);
    expect(link.settingsCommands, hasLength(2));
    await _close(t);
  });

  testWidgets('a closed permission never reveals an editable projection', (
    t,
  ) async {
    final link = _withRemoteEditor()
      ..onRead = AgentSettingsState.SETTINGS_READ_ONLY;
    await _start(t, link);
    await _tap(t, settings);
    expect(find.textContaining('同账号设备可编辑'), findsOneWidget);
    expect(remoteName, findsNothing);
    expect(find.text('回复风格'), findsNothing);
    expect(find.text('保存修改'), findsNothing);
    await _close(t);
  });

  testWidgets(
    'reopening observes a pending request and poll stops after timeout',
    (t) async {
      final link = _withRemoteEditor()
        ..onRead = AgentSettingsState.SETTINGS_PENDING;
      await _start(t, link);
      await t.tap(settings);
      await t.pump();
      await t.pump(const Duration(milliseconds: 150));
      await t.tap(find.byTooltip('关闭侧栏'));
      await t.pumpAndSettle();
      await t.tap(settings);
      await t.pump();
      await t.pump(const Duration(seconds: 46));
      await t.pumpAndSettle();
      expect(find.textContaining('未及时确认'), findsOneWidget);
      expect(link.settingsCommands, hasLength(1));
      await _tap(t, find.byTooltip('关闭侧栏'));
      await _tap(t, find.byKey(const ValueKey('agent-two')));
      await t.pump(const Duration(seconds: 3));
      expect(link.last, 'agent/two');
      await _close(t);
    },
  );

  testWidgets(
    'a fresh controller offers remote chats after discovery without a local agent',
    (t) async {
      final link = _ChatLink()..agents.clear();
      link.snapshot.capabilities = HostCapabilities(
        deviceOnly: true,
        conversations: true,
        accountLink: true,
      );
      link.directory = AccountDirectory(ready: false);
      await _start(t, link, size: const Size(320, 640));
      expect(find.text('连接你的智能体'), findsOneWidget);
      expect(find.text('添加你的第一个智能体'), findsNothing);
      link.directory = AccountDirectory(
        ready: true,
        localDeviceId: 'phone',
        devices: [
          for (var i = 0; i < 2; i++)
            AccountDevice(
              id: 'host-$i',
              name: '书房',
              hostId: 'host-$i',
              online: i == 1,
              agents: [
                AccountAgent(id: 'agent-$i', name: '同名', deviceId: 'host-$i'),
              ],
            ),
        ],
      );
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(link.last, isEmpty);
      expect(find.text('2 位智能体 · 1 / 2 台设备在线'), findsOneWidget);
      expect(
        find.textContaining(RegExp(r'^书房 · host-1( · |$)')),
        findsOneWidget,
      );
      final first = find.byKey(const ValueKey('welcome-remote/agent-1'));
      final second = find.byKey(const ValueKey('welcome-remote/agent-0'));
      expect(t.getTopLeft(first).dy, lessThan(t.getTopLeft(second).dy));
      await _tap(t, first);
      expect(link.last, 'remote/agent-1');
      await t.enterText(_input, '你好');
      await _tap(t, find.byTooltip('发送消息'));
      expect(link.sent.single.conversation.thread, 'remote/agent-1');
      expect(t.takeException(), isNull);
      await _close(t);
    },
  );

  testWidgets(
    'new user can add an agent, edit it in the right panel, and preserve drafts',
    (t) async {
      final link = _ChatLink()..agents.clear();
      await _start(t, link);
      await _tap(t, find.byTooltip('添加智能体'));
      await _tap(t, find.text('保存'));
      expect(find.text('请填写名称、职责和行为指令。'), findsOneWidget);
      final fields = find.descendant(
        of: find.byType(AgentEditor),
        matching: find.byType(TextField),
      );
      await t.enterText(fields.at(0), '小风');
      await t.enterText(fields.at(1), '编辑');
      await t.enterText(fields.at(2), '写一句开场白。');
      await _tap(t, find.text('保存'));
      expect(link.agents.single.member.name, '小风');
      expect(find.byType(AgentEditor), findsNothing);
      await t.enterText(_input, '先记下想法');
      await _tap(t, find.byTooltip('智能体设置'));
      expect(t.getTopLeft(find.byType(AgentEditor)).dx, greaterThan(900));
      await t.enterText(fields.first, '策划');
      await _tap(t, find.byTooltip('关闭侧栏'));
      expect(find.text('放弃未保存的修改？'), findsOneWidget);
      await _tap(t, find.byTooltip('关闭'));
      await _tap(t, find.text('保存'));
      expect(link.agents.single.role, '策划');
      expect(link.agents.single.revision, 2);
      expect(t.widget<TextField>(_input).controller!.text, '先记下想法');
      await _close(t);
    },
  );

  ChatModelOptions profiles({String api = 'c'}) {
    ChatModelLimits limits(bool remote) {
      final input = remote ? 24000 : 6144;
      return ChatModelLimits(
        initial: AgentTuning(
          api: remote,
          modelId: (remote ? api : 'a') * 64,
          temperatureTenths: remote ? 7 : 0,
          maxOutput: 1024,
          maxInput: input,
        ),
        inputCeiling: input,
        outputCeiling: 2048,
        name: remote ? 'fixture-model' : 'Qwen3 · GGUF',
      );
    }

    return ChatModelOptions(
      local: limits(false),
      api: limits(true),
      apiDefault: true,
    );
  }

  for (final size in const [Size(1100, 780), Size(390, 780)]) {
    testWidgets('composer tool mode selects inline on the left at $size', (
      t,
    ) async {
      final link = _ChatLink()
        ..last = 'agent/one'
        ..supportsTools = true
        ..modelOptions = profiles();
      link.toolPolicy.rootDir = '/workspace';
      await _start(t, link, size: size);
      final mode = find.byKey(const ValueKey('chat-tool-mode'));
      final model = find.byKey(const ValueKey('chat-model-picker'));
      final send = find.byTooltip('发送消息');
      expect(
        find.descendant(of: mode, matching: find.text('自主授权')),
        findsOneWidget,
      );
      expect(t.getCenter(mode).dy, closeTo(t.getCenter(send).dy, 1));
      expect(t.getRect(mode).right, lessThanOrEqualTo(t.getRect(model).left));
      expect(t.getRect(model).right, lessThan(t.getRect(send).left));
      await _tap(t, mode);
      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('完全授权'), findsOneWidget);
      expect(link.toolUpdates, isEmpty);
      await _tap(t, find.text('询问'));
      final update = link.toolUpdates.single;
      expect(update.thread, link.last);
      expect(update.toolPolicy.mode, AgentToolMode.ASK);
      expect(update.toolPolicy.enabled, isTrue);
      expect(update.toolPolicy.rootDir, '/workspace');
      expect(find.text('完全授权'), findsNothing);
      expect(
        find.descendant(of: mode, matching: find.text('询问')),
        findsOneWidget,
      );
      expect(link.sent, isEmpty);
      await _close(t);
    });
  }

  testWidgets('composer tool mode can change during generation', (t) async {
    final link = _ChatLink()
      ..last = 'agent/one'
      ..busyThread = 'agent/one'
      ..supportsTools = true
      ..modelOptions = profiles();
    await _start(t, link, size: const Size(1100, 780));
    final mode = find.byKey(const ValueKey('chat-tool-mode'));
    expect(mode, findsOneWidget);
    expect(find.byTooltip('停止生成'), findsOneWidget);
    await _tap(t, mode);
    await _tap(t, find.text('询问'));
    expect(link.toolUpdates.single.toolPolicy.mode, AgentToolMode.ASK);
    expect(find.byTooltip('停止生成'), findsOneWidget);
    expect(find.text('完全授权'), findsNothing);
    await _close(t);
  });

  for (final approve in [true, false]) {
    testWidgets('local approval waits for explicit choice $approve', (t) async {
      final link = _ChatLink()
        ..last = 'agent/one'
        ..supportsTools = true
        ..busyThread = 'agent/one'
        ..approval = AgentToolApproval(
          id: 'call01',
          agentName: '阿墨',
          request: '{"cmd":"pwd"}',
          rootDir: '/workspace',
        );
      await _start(t, link, size: const Size(390, 780));
      expect(find.textContaining('/workspace'), findsOneWidget);
      expect(find.textContaining('pwd'), findsOneWidget);
      await t.pump(const Duration(seconds: 90));
      await _tap(t, find.byKey(const ValueKey('chat-tool-mode')));
      await _tap(t, find.text('询问'));
      expect(link.toolUpdates.single.toolPolicy.mode, AgentToolMode.ASK);
      expect(link.decision, isNull);
      expect(find.textContaining('pwd'), findsOneWidget);
      await _tap(t, find.text(approve ? '允许本次' : '拒绝本次'));
      expect(link.decision?.toolApprovalId, 'call01');
      expect(link.decision?.thread, 'agent/one');
      expect(link.decision?.approveTool, approve);
      expect(find.text('允许本次'), findsNothing);
      expect(link.sent, isEmpty);
      await _close(t);
    });
  }

  testWidgets(
    'local 429 shows the failed provider separately from current model',
    (t) async {
      const detail =
          '服务商：旧服务\n服务地址：https://old.invalid\n模型：org/previous\n建议重试：12 秒后';
      final link = _ChatLink()
        ..last = 'agent/one'
        ..modelOptions = profiles();
      link.messages[link.last] = [
        ChatMessage(
          sequence: 1,
          created: 100,
          author: 'one',
          name: '阿墨',
          state: ChatState.REPLY_FAILED,
          text: '模型接口返回 HTTP 429。模型接口限流，请稍后重试或查看服务额度。',
          rateLimitDetail: detail,
        ),
      ];
      await _start(t, link, size: const Size(390, 780));
      final picker = find.byKey(const ValueKey('chat-model-picker'));
      expect(picker, findsOneWidget);
      final send = find.byTooltip('发送消息');
      expect(t.getCenter(picker).dy, closeTo(t.getCenter(send).dy, 1));
      expect(t.getRect(picker).right, lessThan(t.getRect(send).left));
      expect(t.getRect(send).left - t.getRect(picker).right, lessThan(12));
      expect(find.text('一对一私聊'), findsNothing);
      expect(find.text('资料与工具'), findsNothing);
      expect(find.byTooltip('私聊记忆'), findsNothing);
      expect(find.text('fixture-model'), findsWidgets);
      expect(find.text(detail), findsOneWidget);
      expect(find.text('切换模型'), findsOneWidget);
      expect(link.sent, isEmpty);
      await _close(t);
    },
  );

  final inferenceSwitch = find.byKey(const ValueKey('custom-inference'));
  for (final size in const [Size(320, 640), Size(568, 320), Size(1320, 860)]) {
    testWidgets(
      'agent tuning remains private, reversible and usable at $size',
      (t) async {
        final link = _ChatLink()..modelOptions = profiles();
        link.snapshot.apiDefault = true;
        await _start(t, link, size: size);
        await _tap(t, settings);
        final scrollable = find
            .descendant(
              of: find.byType(AgentEditor),
              matching: find.byType(Scrollable),
            )
            .first;
        Future<void> reveal(Finder finder) async {
          if (finder.evaluate().isEmpty) {
            await t.scrollUntilVisible(finder, 80, scrollable: scrollable);
          }
          await Scrollable.ensureVisible(t.element(finder), alignment: 0.5);
          await t.pumpAndSettle();
        }

        await reveal(inferenceSwitch);
        expect(t.widget<SwitchListTile>(inferenceSwitch).value, isFalse);
        await _tap(t, inferenceSwitch);
        Future<void> adjust(String id, double value) async {
          final s = find.byKey(ValueKey('inference-$id'));
          await reveal(s);
          t.widget<Slider>(s).onChanged!(value);
          await t.pumpAndSettle();
          expect(t.widget<Slider>(s).value, value);
        }

        await adjust('input', 1024);
        await adjust('output', 256);
        await adjust('temperature', 13);
        expect(find.text('1.3'), findsOneWidget);
        expect(find.text('1024 字符'), findsOneWidget);
        expect(link.modelOptions!.api.initial.maxOutput, 1024);
        await _tap(t, find.text('保存'));
        final saved = link.agents.first.tuning;
        expect(saved.api, isTrue);
        expect(saved.maxInput, 1024);
        expect(saved.temperatureTenths, 13);
        expect(saved.maxOutput, 256);
        expect(link.agents.last.hasTuning(), isFalse);
        await _tap(t, settings);
        await reveal(find.text('重置参数'));
        await _tap(t, find.text('重置参数'));
        expect(find.text('0.7'), findsOneWidget);
        expect(find.text('24000 字符'), findsOneWidget);
        await reveal(inferenceSwitch);
        await _tap(t, inferenceSwitch);
        await _tap(t, find.text('保存'));
        expect(link.agents.first.hasTuning(), isFalse);
        expect(t.takeException(), isNull);
        await _close(t);
      },
    );
  }

  testWidgets(
    'agent tuning detects a stale model and clears on backend switch',
    (t) async {
      final link = _ChatLink()..modelOptions = profiles();
      link.snapshot.apiDefault = true;
      link.agents.first.tuning = profiles(api: 'b').api.initial;
      await _start(t, link);
      await _tap(t, settings);
      expect(t.widget<SwitchListTile>(inferenceSwitch).value, isFalse);
      await _tap(t, find.text('保存'));
      expect(find.text('请重新开启独立推理参数或清除旧设置。'), findsOneWidget);
      await _tap(t, find.text('清除旧设置'));
      await _tap(t, inferenceSwitch);
      expect(find.text('24000 字符'), findsOneWidget);
      await _tap(t, find.byType(DropdownButtonFormField<ChatBackend>));
      await _tap(t, find.text('本机 GGUF').last);
      expect(t.widget<SwitchListTile>(inferenceSwitch).value, isFalse);
      await _tap(t, inferenceSwitch);
      expect(find.text('6144 token'), findsOneWidget);
      await _tap(t, find.text('保存'));
      expect(link.agents.first.tuning.api, isFalse);
      expect(link.agents.first.tuning.modelId, 'a' * 64);
      await _close(t);
    },
  );

  testWidgets('agent tuning is absent with a legacy Host', (t) async {
    final link = _ChatLink();
    await _start(t, link);
    await _tap(t, settings);
    expect(inferenceSwitch, findsNothing);
    await _tap(t, find.text('保存'));
    expect(link.agents.first.hasTuning(), isFalse);
    await _close(t);
  });

  testWidgets('account visibility is opt-out, saved per agent and reversible', (
    t,
  ) async {
    final link = _ChatLink();
    await _start(t, link);
    final control = find.byKey(const ValueKey('account-visibility'));
    await _tap(t, find.byTooltip('智能体设置'));
    expect(t.widget<SwitchListTile>(control).value, isTrue);
    await _tap(t, control);
    expect(link.agents.first.hiddenFromAccount, isFalse);
    await _tap(t, find.text('保存'));
    expect(link.agents.first.hiddenFromAccount, isTrue);
    expect(link.agents.last.hasHiddenFromAccount(), isFalse);
    expect(find.byKey(const ValueKey('agent-one')), findsOneWidget);
    await _tap(t, find.byTooltip('智能体设置'));
    expect(t.widget<SwitchListTile>(control).value, isFalse);
    await _tap(t, control);
    await _tap(t, find.text('保存'));
    expect(link.agents.first.hasHiddenFromAccount(), isTrue);
    expect(link.agents.first.hiddenFromAccount, isFalse);
    await _close(t);
  });

  testWidgets(
    'an older Host cannot offer a visibility change it would ignore',
    (t) async {
      final link = _ChatLink()..supportsVisibility = false;
      await _start(t, link);
      await _tap(t, find.byTooltip('智能体设置'));
      expect(find.byKey(const ValueKey('account-visibility')), findsNothing);
      await _tap(t, find.text('保存'));
      expect(link.agents.first.hasHiddenFromAccount(), isFalse);
      await _close(t);
    },
  );

  testWidgets('邀请无智能体手机在桌面群聊中接管验收，默认不勾选', (t) async {
    final link = _ChatLink()..supportsControllers = true;
    link.directory.localDeviceId = 'pc';
    link.directory.devices.add(
      AccountDevice(id: 'phone', hostId: 'mobile', name: '随身手机', online: true),
    );
    await _start(t, link);
    await _tap(t, find.byTooltip('发起群聊'));
    final mobile = find.byKey(const ValueKey('group-controller-phone'));
    expect(t.widget<CheckboxListTile>(mobile).value, isFalse);
    await _tap(t, mobile);
    await t.enterText(find.widgetWithText(TextField, '为这个群取个名字'), '审阅');
    await _tap(t, find.text('创建'));
    expect(link.groups.single.controllers, ['phone']);
    expect(link.groups.single.agentIds, ['one']);
    await _close(t);
  });

  testWidgets('a hidden local agent can only join a local group', (t) async {
    final link = _ChatLink();
    link.agents.first.hiddenFromAccount = true;
    link.directory.devices.add(
      AccountDevice(
        id: 'second',
        hostId: 'other',
        name: '笔记本',
        online: true,
        agents: [
          AccountAgent(id: 'other-agent', deviceId: 'second', name: '松子'),
        ],
      ),
    );
    await _start(t, link);
    await _tap(t, find.byTooltip('发起群聊'));
    final local = find.byKey(const ValueKey('group-candidate-one'));
    final peer = find.byKey(
      const ValueKey('group-candidate-remote/other-agent'),
    );
    expect(t.widget<CheckboxListTile>(peer).onChanged, isNull);
    await _tap(t, local);
    await _tap(t, peer);
    expect(t.widget<CheckboxListTile>(local).onChanged, isNull);
    await _tap(t, peer);
    await _tap(t, local);
    await t.enterText(find.widgetWithText(TextField, '为这个群取个名字'), '本机组');
    await _tap(t, find.text('创建'));
    expect(link.groups.single.agentIds, ['one']);
    await _close(t);
  });

  testWidgets(
    'restore last selection, isolate drafts, retain failed send ID and ignore stale reads',
    (t) async {
      final link = _ChatLink()..last = 'agent/two';
      await _start(t, link);
      expect(find.byKey(const ValueKey('empty-direct-thread')), findsOneWidget);
      expect(find.text('暂无消息'), findsOneWidget);
      expect(find.text('今天'), findsNothing);
      await t.enterText(_input, '未发的草稿');
      await _tap(t, find.byKey(const ValueKey('agent-one')));
      expect(link.drafts['agent/two'], '未发的草稿');
      expect(t.widget<TextField>(_input).controller!.text, isEmpty);
      await t.enterText(_input, '私聊');
      final send = find.byTooltip('发送消息');
      expect(t.getCenter(send).dx, greaterThan(1150));
      link.failSend = true;
      await _tap(t, send);
      expect(t.widget<TextField>(_input).controller!.text, '私聊');
      link.failSend = false;
      await _tap(t, send);
      expect(link.sent, hasLength(2));
      expect(link.sent.first.commandId, link.sent.last.commandId);
      expect(link.sent.last.conversation.thread, 'agent/one');
      expect(t.widget<TextField>(_input).controller!.text, isEmpty);
      final stale = link.nextRead = Completer<Reply>();
      await t.tap(find.byKey(const ValueKey('agent-two')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('agent-one')));
      await t.pump();
      stale.complete(link.reply('agent/two'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('agent/one')), findsOneWidget);
      await _tap(t, find.byKey(const ValueKey('agent-two')));
      expect(t.widget<TextField>(_input).controller!.text, '未发的草稿');
      await _close(t);
    },
  );

  testWidgets(
    'create a group from a private chat and explicitly address only one member',
    (t) async {
      final link = _ChatLink();
      await _start(t, link);
      await _tap(t, find.byTooltip('发起群聊'));
      await t.enterText(find.widgetWithText(TextField, '为这个群取个名字'), '工作室');
      await _tap(t, find.byType(CheckboxListTile).last);
      await _tap(t, find.text('创建'));
      expect(link.groups.single.agentIds, ['one', 'two']);
      expect(link.groups.single.lead, 'one');
      await t.enterText(_input, '群消息');
      await _tap(t, find.byTooltip('发送消息'));
      expect(link.sent.first.conversation.target, isEmpty);
      expect(
        link.sent.first.conversation.thread,
        'group/${link.groups.single.id}',
      );
      await _tap(t, find.text('@ 指定成员'));
      await _tap(t, find.textContaining('@小芽'));
      await t.enterText(_input, '帮忙整理');
      await _tap(t, find.byTooltip('发送消息'));
      expect(link.sent.last.conversation.target, 'two');
      await _close(t);
    },
  );

  testWidgets('remote private chat can create a group without local agents', (
    t,
  ) async {
    final link = _ChatLink()..agents.clear();
    link.snapshot.capabilities.inference = false;
    link.directory = AccountDirectory(
      localDeviceId: 'local-device-id',
      ready: true,
      devices: [
        AccountDevice(
          id: 'remote-device-id',
          hostId: 'remote-host',
          name: '平板',
          platform: 'Android',
          online: true,
          agents: [
            AccountAgent(
              id: 'remote-agent-id',
              deviceId: 'remote-device-id',
              name: '远程编辑',
              avatar: 6,
            ),
          ],
        ),
        AccountDevice(
          id: 'second-device-id',
          hostId: 'second-host',
          name: '台式机',
          platform: 'Linux',
          online: false,
          agents: [
            AccountAgent(
              id: 'second-remote-agent-id',
              deviceId: 'second-device-id',
              name: '远程编辑',
              avatar: 7,
            ),
          ],
        ),
      ],
    );
    await _start(t, link, size: const Size(320, 640));
    await _tap(t, find.byTooltip('打开导航'));
    await _tap(t, find.byKey(const ValueKey('account-agent-remote-agent-id')));
    await _tap(t, find.byTooltip('发起群聊'));
    expect(find.text('平板'), findsWidgets);
    expect(find.text('台式机'), findsWidgets);
    expect(find.text('远程编辑'), findsWidgets);
    await _tap(
      t,
      find.byKey(
        const ValueKey('group-candidate-remote/second-remote-agent-id'),
      ),
    );
    await t.enterText(find.widgetWithText(TextField, '为这个群取个名字'), '跨设备小组');
    final createButton = find.widgetWithText(FilledButton, '创建');
    await t.drag(
      find
          .descendant(
            of: find.byType(Dialog),
            matching: find.byType(Scrollable),
          )
          .first,
      const Offset(0, -320),
    );
    await t.pumpAndSettle();
    await t.tap(createButton);
    await t.pumpAndSettle();
    expect(link.groups, hasLength(1));
    expect(link.groups.single.agentIds, [
      'remote/remote-agent-id',
      'remote/second-remote-agent-id',
    ]);
    expect(link.groups.single.lead, 'remote/remote-agent-id');
    expect(link.groups.single.homeDeviceId, 'local-device-id');

    await t.enterText(_input, '请远程帮我整理');
    await _tap(t, find.byTooltip('选择回复成员'));
    await _tap(t, find.textContaining('@远程编辑 · 平板'));
    await _tap(t, find.byTooltip('发送消息'));
    expect(
      link.sent.single.conversation.thread,
      'group/${link.groups.single.id}',
    );
    expect(link.sent.single.conversation.target, 'remote/remote-agent-id');
    expect(link.sent.single.conversation.text, '请远程帮我整理');
    expect(find.text('配置所选模型后即可回复'), findsNothing);
    expect(t.takeException(), isNull);
    await _close(t);
  });

  testWidgets('group guests can post and mention remote members', (t) async {
    final link = _ChatLink()
      ..last = 'group/guest-group'
      ..snapshot.capabilities.inference = false;
    final profile = AccountAgent(
      id: 'remote-agent-id',
      deviceId: 'home-device-id',
      name: '远程编辑',
      avatar: 6,
    );
    link.directory = AccountDirectory(
      localDeviceId: 'guest-device-id',
      ready: true,
      devices: [
        AccountDevice(
          id: 'home-device-id',
          hostId: 'home-host',
          name: '主持设备',
          platform: 'Linux',
          online: true,
          agents: [profile],
        ),
      ],
    );
    link.groups.add(
      ChatGroup(
        id: 'guest-group',
        revision: 1,
        name: '远程协作',
        agentIds: ['remote/remote-agent-id'],
        lead: 'remote/remote-agent-id',
        homeDeviceId: 'home-device-id',
        participants: [profile],
      ),
    );
    link.messages['group/guest-group'] = [
      ChatMessage(
        sequence: 1,
        name: '其他成员',
        text: '消息正在同步',
        state: ChatState.PUBLISHING,
      ),
    ];
    await _start(t, link);
    expect(find.byType(ThreadPane), findsOneWidget);
    expect(find.text('等待调度设备确认'), findsOneWidget);
    expect(find.byTooltip('群组设置'), findsNothing);

    await t.enterText(_input, '继续整理');
    await _tap(t, find.byTooltip('选择回复成员'));
    await _tap(t, find.textContaining('@远程编辑'));
    await _tap(t, find.byTooltip('发送消息'));
    expect(link.sent.single.conversation.thread, 'group/guest-group');
    expect(link.sent.single.conversation.target, 'remote/remote-agent-id');
    expect(link.sent.single.conversation.text, '继续整理');
    await _close(t);
  });

  testWidgets(
    'a known offline group member can be addressed and queued on demand',
    (t) async {
      final link = _ChatLink()..last = 'group/offline-group';
      link.directory = AccountDirectory(
        localDeviceId: 'local-device-id',
        ready: true,
        devices: [
          AccountDevice(
            id: 'offline-device-id',
            hostId: 'offline-host',
            name: '离线笔记本',
            platform: 'Linux',
            online: false,
            agents: [
              AccountAgent(
                id: 'offline-agent-id',
                deviceId: 'offline-device-id',
                name: '离线成员',
                avatar: 2,
              ),
            ],
          ),
        ],
      );
      link.groups.add(
        ChatGroup(
          id: 'offline-group',
          revision: 1,
          name: '离线测试群',
          agentIds: ['remote/offline-agent-id'],
          lead: 'remote/offline-agent-id',
          homeDeviceId: 'local-device-id',
        ),
      );
      await _start(t, link);
      await t.enterText(_input, '等待远端');
      await _tap(t, find.byTooltip('选择回复成员'));
      await _tap(t, find.textContaining('@离线成员 · 离线笔记本 · 离线'));
      expect(find.text('成员离线，发送后由调度设备在本机排队，5 分钟后超时'), findsOneWidget);
      expect(
        t
            .widget<IconButton>(
              find.ancestor(
                of: find.byTooltip('发送消息'),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed,
        isNotNull,
      );
      expect(link.sent, isEmpty);
      await _tap(t, find.byTooltip('发送消息'));
      expect(link.sent.single.conversation.target, 'remote/offline-agent-id');
      await _close(t);
    },
  );

  testWidgets('archived groups cannot send and cannot edit settings', (
    t,
  ) async {
    final link = _ChatLink()..last = 'group/archived-group';
    link.directory = AccountDirectory(
      localDeviceId: 'local-device-id',
      ready: true,
    );
    link.groups.add(
      ChatGroup(
        id: 'archived-group',
        revision: 2,
        name: '已归档群',
        agentIds: ['one'],
        lead: 'one',
        homeDeviceId: 'local-device-id',
        archived: true,
      ),
    );
    await _start(t, link);
    expect(find.byTooltip('群组设置'), findsNothing);
    expect(find.text('此群已归档，不能继续发送'), findsOneWidget);
    await t.enterText(_input, '不应发送');
    expect(
      t
          .widget<IconButton>(
            find.ancestor(
              of: find.byTooltip('发送消息'),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed,
      isNull,
    );
    expect(link.sent, isEmpty);
    await _close(t);
  });

  testWidgets('group editor caps membership at sixteen', (t) async {
    final link = _ChatLink()..last = 'group/full-group';
    final participants = [
      for (var i = 0; i < 17; i++)
        AccountAgent(
          id: 'agent-$i',
          deviceId: 'device-id',
          name: '成员 $i',
          avatar: i,
        ),
    ];
    link.directory = AccountDirectory(
      localDeviceId: 'local-device-id',
      ready: true,
      devices: [
        AccountDevice(
          id: 'device-id',
          hostId: 'host-id',
          name: '同账号设备',
          platform: 'Linux',
          online: true,
          agents: participants,
        ),
      ],
    );
    link.groups.add(
      ChatGroup(
        id: 'full-group',
        revision: 1,
        name: '满员群',
        agentIds: [for (var i = 0; i < 16; i++) 'remote/agent-$i'],
        lead: 'remote/agent-0',
        homeDeviceId: 'local-device-id',
      ),
    );
    await _start(t, link);
    await _tap(t, find.byTooltip('群组设置'));
    final seventeenth = find.byKey(
      const ValueKey('group-candidate-remote/agent-16'),
    );
    expect(t.widget<CheckboxListTile>(seventeenth).onChanged, isNull);
    expect(find.text('群组成员 · 最多 16 位'), findsOneWidget);
    await _close(t);
  });

  testWidgets('group editor can remove a revoked remote member', (t) async {
    final link = _ChatLink()..last = 'group/stale-group';
    link.directory = AccountDirectory(
      localDeviceId: 'local-device-id',
      ready: true,
    );
    link.groups.add(
      ChatGroup(
        id: 'stale-group',
        revision: 2,
        name: '旧设备群',
        agentIds: ['one', 'remote/revoked-agent'],
        lead: 'one',
        homeDeviceId: 'local-device-id',
      ),
    );
    await _start(t, link);
    await _tap(t, find.byTooltip('群组设置'));
    final stale = find.byKey(
      const ValueKey('group-candidate-remote/revoked-agent'),
    );
    expect(stale, findsOneWidget);
    expect(find.text('设备已撤销的成员'), findsOneWidget);
    await _tap(t, stale);
    await _tap(t, find.widgetWithText(FilledButton, '保存'));
    expect(link.groups.last.agentIds, ['one']);
    await _close(t);
  });

  testWidgets('device modal opens topology and returns to the same draft', (
    t,
  ) async {
    await _start(t, _ChatLink(), size: const Size(1320, 860));
    await t.enterText(_input, '保留未发消息');
    await _tap(t, find.byKey(const ValueKey('devices')));
    await _tap(t, find.text('打开网络拓扑'));
    await t.pumpAndSettle();
    expect(find.text('全网连接概览'), findsOneWidget);
    await _tap(t, find.byKey(const ValueKey('settings-device-overview')));
    expect(find.byKey(const ValueKey('local-device')), findsOneWidget);
    await _tap(t, find.byKey(const ValueKey('settings-back')));
    await t.pumpAndSettle();
    expect(find.text('打开网络拓扑'), findsNothing);
    expect(t.widget<TextField>(_input).controller!.text, '保留未发消息');
    await _close(t);
  });

  testWidgets('a conversation starter only prepares an editable draft', (
    t,
  ) async {
    final link = _ChatLink()..last = 'agent/one';
    await _start(t, link);
    await _tap(t, find.text('制定计划'));
    final input = t.widget<TextField>(_input);
    expect(input.controller!.text, contains('可执行的步骤'));
    expect(input.focusNode!.hasFocus, isTrue);
    expect(find.text('制定计划'), findsNothing);
    expect(find.byKey(const ValueKey('empty-direct-thread')), findsOneWidget);
    await _close(t);
  });

  testWidgets('sidebar filtering preserves active chat and draft', (t) async {
    final link = _ChatLink();
    await _start(t, link);
    await t.enterText(_input, '尚未发送');
    final filter = find.byKey(const ValueKey('sidebar-filter'));
    await t.enterText(filter, '小芽');
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('agent-one')), findsNothing);
    expect(find.byKey(const ValueKey('agent-two')), findsOneWidget);
    expect(t.widget<TextField>(_input).controller!.text, '尚未发送');
    await _tap(t, find.byTooltip('清除搜索'));
    expect(find.byKey(const ValueKey('agent-one')), findsOneWidget);
    await _close(t);
  });

  testWidgets(
    'device visibility follows live status and a missing pinned model cannot fall back',
    (t) async {
      final link = _ChatLink();
      link.agents.first.backend = ChatBackend.DEVICE_API;
      link.directory = AccountDirectory(
        ready: true,
        devices: [
          AccountDevice(
            id: 'living',
            hostId: 'living-host',
            name: '客厅',
            online: false,
          ),
        ],
      );
      await _start(t, link);
      expect(find.text('在线'), findsNWidgets(link.agents.length));
      expect(find.text('离线'), findsOneWidget);
      expect(find.text('客厅'), findsOneWidget);
      expect(find.text('配置所选模型后即可回复'), findsOneWidget);
      await t.enterText(_input, '请勿静默切换');
      expect(
        t.widget<IconButton>(find.byType(IconButton).last).onPressed,
        isNull,
      );
      await _tap(t, find.byTooltip('收起书房'));
      expect(find.byKey(const ValueKey('agent-one')), findsNothing);
      expect(find.byType(ThreadPane), findsOneWidget);
      expect(link.sent, isEmpty);
      await _close(t);
    },
  );

  testWidgets(
    'activity follows its own route, sleep keeps a draft and wake never auto-sends',
    (t) async {
      final link = _ChatLink();
      final computer = AccountDevice(
        id: 'home',
        hostId: 'host-b',
        name: '客厅电脑',
        platform: 'Linux',
        online: true,
        activity: DeviceActivity.ACTIVITY_BUSY,
        lastSeenAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        agents: [AccountAgent(id: 'helper', name: '远程助手', deviceId: 'home')],
      );
      link.directory.devices.add(computer);
      await _start(t, link);
      String status() => t
          .widget<Text>(find.byKey(const ValueKey('host-status-host-b')))
          .data!;
      expect(status(), '忙碌');
      await _tap(t, find.byKey(const ValueKey('account-agent-helper')));
      expect(find.text('客厅电脑 · 忙碌'), findsOneWidget);
      await t.enterText(_input, '等电脑唤醒后再发');
      computer
        ..online = false
        ..activity = DeviceActivity.ACTIVITY_SUSPENDING;
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(status(), '休眠');
      expect(find.text('客厅电脑 · 休眠'), findsOneWidget);
      expect(find.text('设备休眠，发送后仅在本机排队，5 分钟后超时'), findsOneWidget);
      expect(
        t
            .widget<IconButton>(
              find.ancestor(
                of: find.byTooltip('发送消息'),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed,
        isNotNull,
      );
      computer
        ..online = true
        ..activity = DeviceActivity.ACTIVITY_IDLE;
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(status(), '在线');
      expect(find.text('等电脑唤醒后再发'), findsOneWidget);
      expect(link.sent, isEmpty);
      await _tap(t, find.byTooltip('发送消息'));
      expect(link.sent.single.conversation.text, '等电脑唤醒后再发');
      await _close(t);
    },
  );

  testWidgets('account agents open remote chats', (t) async {
    final link = _ChatLink();
    final onlineHost = String.fromCharCodes(List.filled(64, 0x61));
    final accountOnlyHost = String.fromCharCodes(List.filled(64, 0x62));
    link.directory = AccountDirectory(
      ready: true,
      devices: [
        AccountDevice(
          id: 'private-device-uuid',
          hostId: onlineHost,
          name: '客厅云端名',
          platform: 'Linux',
          online: true,
          agents: [
            AccountAgent(
              id: 'cloud-agent-online',
              deviceId: 'private-device-uuid',
              name: '同名成员',
              avatar: 3,
            ),
          ],
        ),
        AccountDevice(
          id: 'another-private-device-uuid',
          hostId: accountOnlyHost,
          name: '客厅',
          platform: 'Android',
          online: false,
          agents: [
            AccountAgent(
              id: 'cloud-agent-offline',
              deviceId: 'another-private-device-uuid',
              name: '离线成员',
              avatar: 4,
            ),
          ],
        ),
      ],
    );
    link.snapshot.capabilities.inference = false;
    await _start(t, link);

    expect(find.byKey(ValueKey('host-$onlineHost')), findsOneWidget);
    expect(find.byKey(ValueKey('host-$accountOnlyHost')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('account-agent-cloud-agent-online')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('account-agent-cloud-agent-offline')),
      findsOneWidget,
    );
    expect(find.text('客厅'), findsOneWidget);
    expect(find.text('客厅云端名'), findsOneWidget);
    expect(find.text('private-device-uuid'), findsNothing);
    expect(find.text('another-private-device-uuid'), findsNothing);

    expect(
      t.widget<Text>(find.byKey(ValueKey('host-status-$onlineHost'))).data,
      '在线',
    );
    expect(
      t.widget<Text>(find.byKey(ValueKey('host-status-$accountOnlyHost'))).data,
      '离线',
    );
    expect(find.byTooltip('Linux · 同账号在线'), findsOneWidget);
    final offlineAgent = find.byKey(
      const ValueKey('account-agent-cloud-agent-offline'),
    );
    expect(
      t
          .widget<Opacity>(
            find.descendant(of: offlineAgent, matching: find.byType(Opacity)),
          )
          .opacity,
      .55,
    );

    await _tap(
      t,
      find.byKey(const ValueKey('account-agent-cloud-agent-online')),
    );
    expect(find.byType(ThreadPane), findsOneWidget);
    expect(find.text('同名成员').first, findsOneWidget);
    expect(find.text('客厅云端名 · 在线'), findsOneWidget);
    expect(find.text('private-device-uuid'), findsNothing);
    await t.enterText(_input, '从设备 A 发给设备 B');
    await _tap(t, find.byTooltip('发送消息'));
    expect(link.sent.single.conversation.thread, 'remote/cloud-agent-online');
    expect(link.sent.single.conversation.text, '从设备 A 发给设备 B');
    expect(
      link.sent.every(
        (command) =>
            command.hasConversation() &&
            !command.hasInspection() &&
            !command.conversation.allowFiles &&
            !command.conversation.hasGoalOptions() &&
            !command.conversation.hasFactSelection(),
      ),
      isTrue,
    );

    // A known offline account device can receive a locally queued message.
    await _tap(
      t,
      find.byKey(const ValueKey('account-agent-cloud-agent-offline')),
    );
    expect(find.text('离线成员'), findsWidgets);
    await t.enterText(_input, '等设备上线');
    await t.pumpAndSettle();
    expect(find.text('设备离线，发送后仅在本机排队，5 分钟后超时'), findsOneWidget);
    expect(
      t
          .widget<IconButton>(
            find.ancestor(
              of: find.byTooltip('发送消息'),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed,
      isNotNull,
    );
    expect(find.text('配置所选模型后即可回复'), findsNothing);
    expect(link.sent.length, 1);
    await _tap(t, find.byTooltip('发送消息'));
    expect(link.sent.last.conversation.thread, 'remote/cloud-agent-offline');
    expect(link.sent.last.conversation.text, '等设备上线');

    await _close(t);
  });

  testWidgets('settings and sidebar share account connectivity', (t) async {
    final link = _ChatLink();
    link.directory = AccountDirectory(
      ready: true,
      devices: [
        AccountDevice(
          id: 'device-a',
          hostId: 'dual',
          name: '书桌电脑',
          platform: 'Linux',
          online: false,
        ),
        AccountDevice(
          id: 'device-b',
          hostId: 'phone',
          name: '随身手机',
          platform: 'Android',
          lastSeenAt: 1700000000,
          online: false,
        ),
      ],
    );
    await _start(t, link);
    expect(find.byTooltip('Linux · 同账号离线'), findsOneWidget);
    await _tap(t, _settings);
    await _tap(t, find.text('设备与 Harness').first);
    expect(find.text('书桌电脑'), findsOneWidget);
    expect(find.text('随身手机'), findsOneWidget);
    expect(find.text('Linux · 同账号离线'), findsOneWidget);
    expect(find.textContaining('Android · 同账号离线 · 上次在线'), findsOneWidget);
    expect(find.text('已同步'), findsOneWidget);
    link.directory.devices.first.activity = DeviceActivity.ACTIVITY_SUSPENDING;
    link.directory.devices.last
      ..online = true
      ..lastSeenAt = DateTime.now().millisecondsSinceEpoch ~/ 1000
      ..activity = DeviceActivity.ACTIVITY_BUSY;
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(find.text('Linux · 系统已报告即将休眠'), findsOneWidget);
    for (final pair in {'dual': '休眠', 'phone': '忙碌'}.entries) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey('settings-host-${pair.key}')),
          matching: find.text(pair.value),
        ),
        findsOneWidget,
      );
    }
    link.directory
      ..ready = false
      ..syncPaused = true;
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(find.text('重连中'), findsOneWidget);
    expect(find.text('Linux · 同账号待同步'), findsOneWidget);
    for (final pair in {'dual': '待同步', 'phone': '待同步'}.entries) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey('settings-host-${pair.key}')),
          matching: find.text(pair.value),
        ),
        findsOneWidget,
      );
    }
    expect(find.textContaining('device-b'), findsNothing);
    expect(t.takeException(), isNull);
    await _close(t);
  });

  testWidgets('workspace has no separate collaboration or task-history entry', (
    t,
  ) async {
    await _start(t, _ChatLink());

    expect(find.byKey(const ValueKey('collaboration')), findsNothing);
    expect(find.byKey(const ValueKey('history')), findsNothing);
    expect(find.byKey(const ValueKey('remote-sessions-entry')), findsNothing);
    expect(find.text('跨设备协作'), findsNothing);
    expect(find.text('跨设备会话'), findsNothing);
    expect(find.text('任务与记录'), findsNothing);

    await _close(t);
  });

  testWidgets(
    'a paused account directory retains drafts without sending on recovery',
    (t) async {
      final link = _ChatLink();
      link.directory = AccountDirectory(
        ready: true,
        devices: [
          AccountDevice(
            id: 'device',
            hostId: 'computer',
            name: '笔记本',
            online: true,
            agents: [
              AccountAgent(id: 'editor', deviceId: 'device', name: '云端编辑'),
            ],
          ),
        ],
      );
      await _start(t, link);
      await _tap(t, find.byKey(const ValueKey('account-agent-editor')));
      // Even if an older Host leaves the heartbeat set, the snapshot is stale.
      link.directory
        ..ready = false
        ..syncPaused = true;
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(find.text('设备目录重连中'), findsOneWidget);
      expect(find.text('笔记本 · 待同步'), findsOneWidget);
      expect(find.textContaining('草稿会保留，恢复后请手动发送'), findsOneWidget);
      expect(find.byTooltip('发起群聊'), findsNothing);
      const text = '未发出的内容';
      await t.enterText(_input, text);
      await t.pump(const Duration(seconds: 1));
      expect(link.drafts['remote/editor'], text);
      expect(
        t
            .widget<IconButton>(
              find.ancestor(
                of: find.byTooltip('发送消息'),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed,
        isNull,
      );
      link.directory
        ..ready = true
        ..syncPaused = false;
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(find.text('设备目录重连中'), findsNothing);
      expect(find.text('笔记本 · 在线'), findsOneWidget);
      expect(t.widget<TextField>(_input).controller!.text, text);
      expect(link.sent, isEmpty);
      await _tap(t, find.byTooltip('发送消息'));
      expect(link.sent.single.conversation.text, text);
      expect(link.sent.single.conversation.thread, 'remote/editor');
      await _close(t);
    },
  );

  for (final size in const [Size(390, 780), Size(1320, 860)]) {
    testWidgets('task copies require reviewed counts on this device at $size', (
      t,
    ) async {
      final link = _ChatLink()
        ..last = 'agent/one'
        ..syncPolicy = TaskSyncPolicy(
          deviceOnly: true,
          binding: 'a' * 32,
          revision: 1,
        )
        ..copies = TaskCopyReview();
      link.drafts['agent/one'] = '不丢失本机草稿';
      await _start(t, link, size: size);
      if (size.width < 600) await _tap(t, find.byTooltip('打开导航'));
      await _tap(t, _settings);
      await t.enterText(find.widgetWithText(TextField, '搜索设置'), '任务同步');
      await t.pumpAndSettle();
      await _tap(t, find.text('资料与授权').first);
      final open = find.byKey(const ValueKey('check-task-copies'));
      final clear = find.byKey(const ValueKey('delete-task-copies'));
      final close = find.byKey(const ValueKey('close-task-copies'));
      final toggle = find.byKey(const ValueKey('task-sync'));
      expect(link.copyCommands, isEmpty);
      await _tap(t, open);
      expect(find.text('2 个会话'), findsOneWidget);
      expect(find.text('18 条事件'), findsOneWidget);
      expect(find.textContaining('操作无法撤销'), findsOneWidget);
      await _tap(t, close);
      expect(
        link.copyCommands.single.action,
        ConversationAction.CHECK_TASK_COPIES,
      );
      await _tap(t, open);
      link.syncPolicy = TaskSyncPolicy(
        deviceOnly: true,
        binding: 'b' * 32,
        revision: 1,
      );
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      await _tap(t, clear);
      expect(find.textContaining('请重新核对'), findsOneWidget);
      expect(link.copyCommands, hasLength(2));
      await _tap(t, close);
      link.loseReceipt = true;
      await _tap(t, open);
      await _tap(t, clear);
      expect(find.text('上次删除结果尚未确认'), findsOneWidget);
      expect(clear, findsNothing);
      await _tap(t, close);
      expect(t.widget<Switch>(toggle).onChanged, isNull);
      await t.pump(const Duration(seconds: 5));
      expect(link.copyCommands, hasLength(4));
      link.loseReceipt = false;
      await _tap(t, open);
      await _tap(t, clear);
      expect(clear, findsNothing);
      expect(find.textContaining('已从云端删除 2 个会话和 18 条事件'), findsOneWidget);
      await _tap(t, close);
      expect(t.widget<Switch>(toggle).value, isFalse);
      expect(t.widget<Switch>(toggle).onChanged, isNotNull);
      link.noCopies = true;
      await _tap(t, open);
      expect(find.text('这台设备没有云端任务副本。'), findsOneWidget);
      expect(clear, findsNothing);
      await _tap(t, close);
      expect(link.copyCommands, hasLength(7));
      expect(link.syncChanges, isEmpty);
      expect(link.drafts['agent/one'], '不丢失本机草稿');
      expect(t.takeException(), isNull);
      await _close(t);
    });

    testWidgets(
      'task sync requires scoped opt-in and preserves chat at $size',
      (t) async {
        final link = _ChatLink()
          ..last = 'agent/one'
          ..syncPolicy = TaskSyncPolicy(
            deviceOnly: true,
            binding: 'a' * 32,
            revision: 1,
          );
        link.drafts['agent/one'] = '本地草稿';
        await _start(t, link, size: size);
        if (size.width < 600) await _tap(t, find.byTooltip('打开导航'));
        await _tap(t, _settings);
        await t.enterText(find.widgetWithText(TextField, '搜索设置'), '任务同步');
        await t.pumpAndSettle();
        await _tap(t, find.text('资料与授权').first);
        final toggle = find.byKey(const ValueKey('task-sync'));
        expect(t.widget<Switch>(toggle).value, isFalse);
        await _tap(t, toggle);
        expect(find.textContaining('双方在线时端到端加密传送，离线只在发送设备排队'), findsOneWidget);
        expect(link.syncChanges, isEmpty);
        await _tap(t, find.text('保持关闭'));
        expect(link.syncChanges, isEmpty);
        await _tap(t, toggle);
        await _tap(t, find.text('仅同步新任务'));
        expect(t.widget<Switch>(toggle).value, isTrue);
        expect(link.syncChanges.single.confirmTaskUpload, isTrue);
        await _tap(t, toggle);
        expect(t.widget<Switch>(toggle).value, isFalse);
        expect(link.syncChanges.length, 2);
        expect(link.syncChanges.last.confirmTaskUpload, isFalse);
        await _tap(t, toggle);
        link.syncPolicy = TaskSyncPolicy(
          deviceOnly: true,
          binding: 'b' * 32,
          revision: 1,
        );
        await t.pump(const Duration(seconds: 4));
        await t.pumpAndSettle();
        await _tap(t, find.text('仅同步新任务'));
        expect(link.syncChanges, hasLength(2));
        expect(t.widget<Switch>(toggle).value, isFalse);
        expect(link.drafts['agent/one'], '本地草稿');
        expect(link.sent, isEmpty);
        expect(t.takeException(), isNull);
        await _close(t);
      },
    );
  }

  testWidgets(
    'sync settings explain local drafts, relay, direct transport and task sync',
    (t) async {
      final link = _ChatLink();
      await _start(t, link, size: const Size(390, 780));
      await _tap(t, find.byTooltip('打开导航'));
      await _tap(t, _settings);
      await t.enterText(find.widgetWithText(TextField, '搜索设置'), '任务同步');
      await t.pumpAndSettle();
      await _tap(t, find.text('资料与授权').first);
      expect(find.text('任务数据与隐私'), findsOneWidget);
      await _tap(t, find.text('设置').first);
      await _tap(t, find.text('会话与同步').first);
      expect(find.textContaining('未发送的草稿不会自动投递'), findsOneWidget);
      expect(find.text('临时共享'), findsOneWidget);
      expect(find.text('跨设备编辑'), findsOneWidget);
      expect(find.text('默认关闭'), findsOneWidget);
      expect(find.text('端到端加密'), findsNWidgets(2));
      expect(find.text('设备直连'), findsNothing);
      await t.ensureVisible(find.text('模型调用'));
      await t.pumpAndSettle();
      expect(find.text('同账号可见'), findsOneWidget);
      expect(t.takeException(), isNull);
      await _close(t);
    },
  );

  testWidgets('account device rows fit the narrow navigation drawer', (
    t,
  ) async {
    final link = _ChatLink();
    link.directory = AccountDirectory(
      ready: true,
      devices: [
        for (var i = 0; i < 5; i++)
          AccountDevice(
            id: 'device-$i',
            hostId: 'host-$i',
            name: '设备名称很长以测试窄屏显示 $i',
            platform: 'Android',
            online: i.isEven,
            agents: [
              AccountAgent(
                id: 'agent-$i',
                deviceId: 'device-$i',
                name: '智能体名称很长 $i',
                avatar: i,
              ),
            ],
          ),
      ],
    );
    await _start(t, link, size: const Size(320, 640));
    await _tap(t, find.byTooltip('打开导航'));
    expect(find.byKey(const ValueKey('host-host-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('account-agent-agent-0')), findsOneWidget);
    await _tap(t, find.byKey(const ValueKey('account-agent-agent-0')));
    expect(find.byType(ThreadPane), findsOneWidget);
    expect(t.takeException(), isNull);
    await _close(t);
  });

  for (final size in const [Size(360, 740), Size(1320, 860)]) {
    testWidgets('settings show local data on demand at $size', (t) async {
      await _start(t, _ChatLink(), size: size);
      if (size.width < 795) await _tap(t, find.byTooltip('打开导航'));
      await _tap(t, _settings);
      await t.enterText(find.widgetWithText(TextField, '搜索设置'), '数据目录');
      await t.pumpAndSettle();
      await _tap(t, find.text('设备存储').first);
      expect(find.text('关于 OnAgents'), findsOneWidget);
      expect(find.text('model-provider.json'), findsNothing);
      await _tap(t, find.text('关于 OnAgents'));
      expect(find.text('本机数据目录'), findsOneWidget);
      expect(find.byType(SelectableText), findsOneWidget);
      for (final name in [
        'model-provider.json',
        'supabase-account.json',
        'workspace.sqlite3',
        'hosts.sqlite3',
        'conversations.sqlite3',
      ]) {
        expect(find.text(name), findsOneWidget);
      }
      await _tap(t, find.text('关闭'));
      if (size.width < 760) {
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
      }
      await _tap(t, find.byKey(const ValueKey('settings-back')));
      expect(find.byType(SettingsPage), findsNothing);
      if (size.width < 795) await _tap(t, find.byTooltip('打开导航'));
      await _tap(t, _settings);
      expect(
        find.text('关于 OnAgents'),
        size.width < 760 ? findsNothing : findsOneWidget,
      );
      expect(t.takeException(), isNull);
      await _close(t);
    });
  }

  for (final size in const [Size(320, 640), Size(568, 320), Size(1320, 860)]) {
    testWidgets('settings, model editor, and sign out at $size', (t) async {
      final old = IOOverrides.current;
      IOOverrides.global = _PrivateFiles();
      addTearDown(() => IOOverrides.global = old);
      final link = _ChatLink();
      final auth = FakeAuth();
      await _start(t, link, size: size, auth: auth);
      if (size.width < 795) await _tap(t, find.byTooltip('打开导航'));
      await _tap(t, _settings);
      expect(find.byType(SettingsPage), findsOneWidget);
      await t.enterText(find.widgetWithText(TextField, '搜索设置'), '模型接口');
      await t.pumpAndSettle();
      await _tap(t, find.text('模型与推理').first);
      expect(find.text('设备默认模型'), findsOneWidget);
      await _tap(t, find.text('添加接口'));
      expect(find.byType(ModelSettingsPage), findsOneWidget);
      await _tap(t, find.text('保存'));
      expect(find.textContaining('请填写接口密钥'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      if (size.width < 760) {
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
      }
      await _tap(t, find.byTooltip('清空搜索'));
      await _tap(t, find.text('账户').last);
      expect(find.text('@tester'), findsOneWidget);
      expect(find.text('GitHub'), findsOneWidget);
      await _tap(t, find.byKey(const ValueKey('sign-out')));
      await _tap(t, find.text('退出').last);
      expect(auth.logouts, 1);
      expect(find.text('使用 GitHub 登录'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byType(WorkspacePage), findsNothing);
      await _close(t);
    });
  }

  for (final size in const [Size(320, 640), Size(568, 320), Size(1320, 860)]) {
    testWidgets(
      'compact workspace and settings remain usable at $size',
      (t) async {
        final link = _ChatLink()..last = 'agent/one';
        await _loadCompactCaptureFonts(t);
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          RepaintBoundary(
            key: const ValueKey('compact-capture-root'),
            child: OnAgents(transport: link, auth: FakeAuth()),
          ),
        );
        await t.pumpAndSettle();
        expect(find.byType(WorkspacePage), findsOneWidget);
        expect(find.byKey(const ValueKey('message-input')), findsOneWidget);
        final prefix = Platform.environment['OA_COMPACT_CAPTURE_PREFIX'];
        final pictures = Platform.environment['OA_TEST_PICTURES'];
        Future<void> capture(String suffix) async {
          if (prefix == null || pictures == null) return;
          final boundary = t.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('compact-capture-root')),
          );
          await t.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 1);
            final data = await image.toByteData(format: ImageByteFormat.png);
            await Directory(pictures).create(recursive: true);
            await File(
              '$pictures/$prefix$suffix-${size.width.toInt()}x${size.height.toInt()}.png',
            ).writeAsBytes(data!.buffer.asUint8List());
            image.dispose();
          });
        }

        await capture('-start');
        if (prefix != null && pictures != null) {
          addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
          t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
          await t.pumpAndSettle();
          await _tap(t, find.byTooltip('智能体设置'));
          await capture('-editor-dark');
          await _tap(t, find.byTooltip('关闭侧栏'));
          t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
          await t.pumpAndSettle();
        }
        await t.tap(find.byKey(const ValueKey('message-input')));
        await t.enterText(
          find.byKey(const ValueKey('message-input')),
          '检查窄屏输入',
        );
        await t.pumpAndSettle();
        expect(find.text('检查窄屏输入'), findsOneWidget);

        await capture('');
        if (size.width < 795) await _tap(t, find.byTooltip('打开导航'));
        await _tap(t, find.byKey(const ValueKey('settings')));
        expect(find.byType(SettingsPage), findsOneWidget);
        await t.enterText(find.widgetWithText(TextField, '搜索设置'), '外观');
        await t.pumpAndSettle();
        await _tap(t, find.text('外观').last);
        expect(find.text('外观模式'), findsOneWidget);
        await capture('-settings');
        if (prefix != 'before') {
          t.platformDispatcher.textScaleFactorTestValue = 1.8;
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
        }
        expect(t.takeException(), isNull);
        await _close(t);
      },
      variant: Platform.environment.containsKey('OA_TEST_FONT')
          ? TargetPlatformVariant.only(TargetPlatform.linux)
          : const DefaultTestVariant(),
    );
  }
  testWidgets(
    'notification settings ask explicitly and mute one shared group',
    (t) async {
      const channel = MethodChannel('dev.looopmax.onagents/notifications.v1');
      var authorization = 'notDetermined';
      var enabled = false;
      final muted = <String>{};
      final calls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'requestPermission') authorization = 'allowed';
        if (call.method == 'setEnabled') {
          enabled = (call.arguments as Map)['enabled'] as bool;
        }
        if (call.method == 'setMuted') {
          final arguments = call.arguments as Map;
          if (arguments['muted'] as bool) {
            muted.add(arguments['threadId'] as String);
          } else {
            muted.remove(arguments['threadId'] as String);
          }
        }
        return <String, Object>{
          'authorization': authorization,
          'enabled': enabled,
          'mutedThreads': muted.toList(),
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final link = _withSharedGroup();
      await _start(t, link, size: const Size(320, 640));
      await _tap(t, find.byTooltip('打开导航'));
      await _tap(t, _settings);
      await t.enterText(find.widgetWithText(TextField, '搜索设置'), '通知');
      await t.pumpAndSettle();
      await _tap(t, find.text('通知').last);
      await _tap(t, find.byKey(const ValueKey('system-notifications-enabled')));
      expect(calls, containsAllInOrder(['requestPermission', 'setEnabled']));
      expect(enabled, isTrue);
      final groupMute = find.byKey(
        const ValueKey('notification-mute-toggle-book'),
      );
      expect(groupMute, findsOneWidget);
      await _tap(t, groupMute);
      expect(muted, {'group/book'});
      authorization = 'denied';
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.text('前往系统设置'), findsOneWidget);
      await _tap(t, find.text('前往系统设置'));
      expect(calls, contains('openSettings'));
      expect(t.takeException(), isNull);
      await _close(t);
    },
  );

  testWidgets(
    'unread tail notifications are deduplicated and skip the open chat',
    (t) async {
      const channel = MethodChannel('dev.looopmax.onagents/notifications.v1');
      final notices = <Map<Object?, Object?>>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'showUnread') {
          notices.add(Map<Object?, Object?>.from(call.arguments as Map));
        }
        return <String, Object>{
          'authorization': 'allowed',
          'enabled': true,
          'mutedThreads': const <String>[],
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final link = _withSharedGroup()..last = 'agent/one';
      await _start(t, link, size: const Size(390, 790));
      link.messages[_shared]!.add(_groupRow(2));
      link.unread[_shared] = 2;
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(notices, [
        {'threadId': 'group/book', 'tail': 2},
      ]);
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(notices, hasLength(1));
      expect(t.takeException(), isNull);
      await _close(t);
    },
  );

  testWidgets('an open shared conversation does not issue a system alert', (
    t,
  ) async {
    const channel = MethodChannel('dev.looopmax.onagents/notifications.v1');
    final notices = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'showUnread') notices.add(call);
      return <String, Object>{
        'authorization': 'allowed',
        'enabled': true,
        'mutedThreads': const <String>[],
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final link = _withSharedGroup();
    await _start(t, link, size: const Size(390, 790));
    link.messages[_shared]!.add(_groupRow(2));
    link.unread[_shared] = 1;
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(notices, isEmpty);
    expect(link.confirmed, [1, 2]);
    expect(link.unread, isEmpty);
    await _close(t);
  });
}
