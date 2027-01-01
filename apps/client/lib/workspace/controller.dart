import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';

import 'devices.dart';

/// Coordinates the selected chat without coupling it to the task inspector.
/// Selection, draft and reply callbacks are bound to immutable thread ids.
class WorkspaceController extends ChangeNotifier {
  WorkspaceController(this.session, this.account, {this.directory, this.auth})
    : client = ConversationClient(session.transport, account.id) {
    _subscription = session.changes.listen((_) => _syncConnection());
    _syncConnection();
  }

  final DeviceDirectory? directory;
  final GitHubAuth? auth;
  late final personalTemplates = PersonalTemplateStore(account.id);
  final _removed = <String>{};
  String? _publishedId;
  DateTime? _retryPublish;

  Future<void> _publish(String id) async {
    _publishedId = id;
    try {
      await directory!.publish(
        account.id,
        id,
        session.view?.device.architecture ?? '',
      );
    } catch (_) {
      if (_publishedId == id) {
        _publishedId = null;
        _retryPublish = DateTime.now().add(const Duration(minutes: 5));
      }
    }
  }

  Future<bool> removeDevice(AccountDevice peer) async {
    final local = localDeviceId;
    if (_disposed ||
        !directoryReady ||
        local.isEmpty ||
        local == peer.id ||
        !accountDevices.any(
          (d) => d.id == peer.id && d.hostId == peer.hostId,
        ) ||
        directory == null) {
      return false;
    }
    if (!await directory!.remove(account.id, local, peer.id, peer.hostId) ||
        _disposed ||
        localDeviceId != local) {
      return false;
    }
    _removed.add(peer.id);
    _directory = _directory!.deepCopy()
      ..devices.removeWhere((d) => d.id == peer.id);
    notifyListeners();
    return true;
  }

  final LocalSession session;
  final GitHubAccount account;
  final ConversationClient client;
  late final StreamSubscription<void> _subscription;
  ConversationView book = ConversationView();
  bool loaded = false;
  bool saving = false;
  bool reading = false;
  bool _disposed = false;
  bool _connected = false;
  int _generation = 0;
  Timer? _poll, _draftTimer, _directoryTimer;
  bool _readingDirectory = false;
  final _acknowledging = <(String, int)>{};
  (String, int)? _lastVisible;
  AccountDirectory? _directory;
  List<AccountDevice> get accountDevices => _directory?.devices ?? const [];
  String get localDeviceId => _directory?.localDeviceId ?? '';
  bool get controlsOtherHosts =>
      session.view?.capabilities.accountLink == true &&
      !session.supportsInference;
  bool get directoryReady => online && _directory?.ready == true;
  bool get directoryPaused => online && _directory?.syncPaused == true;
  bool get hasDirectory => _directory != null;
  List<WorkspaceDevice> get devices => WorkspaceDevice.merge(
    accounts: accountDevices,
    connected: session.online,
    directoryReady: directoryReady,
  );
  String get localStatus => session.online
      ? session.working || book.busyThread.startsWith('agent/')
            ? '忙碌'
            : '在线'
      : session.connecting
      ? '连接中'
      : session.stopped
      ? '已停止'
      : '离线';
  bool get isRemote => selected.startsWith('remote/');
  AccountDevice? get remoteDevice => isRemote
      ? accountDevices
            .where((d) => d.agents.any((a) => 'remote/${a.id}' == selected))
            .firstOrNull
      : null;
  AccountAgent? get remoteAgent {
    if (!isRemote) return null;
    return remoteDevice?.agents
            .where((a) => 'remote/${a.id}' == selected)
            .firstOrNull ??
        (book.thread == selected && book.hasRemoteAgent()
            ? book.remoteAgent
            : null);
  }

  bool get remoteOnline => directoryReady && remoteDevice?.reachable() == true;
  bool get remoteQueueable =>
      remoteOnline ||
      (book.deviceOnly && directoryReady && remoteDevice != null);
  bool get remoteSuspending =>
      directoryReady && remoteDevice?.sleeping() == true;
  bool get remoteUnavailable =>
      isRemote && directoryReady && remoteDevice == null;
  final _drafts = <String, String>{};
  final _draftBases = <String, String>{};
  final _retries =
      <
        String,
        ({String text, String target, String id, FactSelection? facts})
      >{};
  FactSelection? _selectedFacts;
  Future<void> _draftQueue = Future.value();
  String selected = '';
  String error = '';
  String get name =>
      prefs.displayName.isEmpty ? account.name : prefs.displayName;
  ChatPreferences get prefs => book.preferences;
  ChatAgent? get agent =>
      book.agents.where((a) => selected == 'agent/${a.id}').firstOrNull;
  ChatGroup? get group =>
      book.groups.where((g) => selected == 'group/${g.id}').firstOrNull;
  ChatAgent _member(AccountAgent profile) => ChatAgent(
    id: 'remote/${profile.id}',
    member: Member(name: profile.name, avatar: profile.avatar),
    role: memberDeviceLabel('remote/${profile.id}'),
    style: 'auto',
  );

  AccountDevice? _source(String id) => accountDevices
      .where((d) => d.agents.any((a) => 'remote/${a.id}' == id))
      .firstOrNull;

  List<ChatAgent> get groupCandidates => [
    ...book.agents,
    if (directoryReady)
      for (final remote in accountDevices) ...remote.agents.map(_member),
  ];

  ChatAgent? findAgent(String id) {
    if (!id.startsWith('remote/')) {
      return book.agents.where((a) => a.id == id).firstOrNull;
    }
    final profile =
        _source(id)?.agents.where((a) => 'remote/${a.id}' == id).firstOrNull ??
        group?.participants.where((a) => 'remote/${a.id}' == id).firstOrNull;
    return profile == null ? null : _member(profile);
  }

  String memberDeviceLabel(String id) {
    if (!id.startsWith('remote/')) return '本机';
    return accountDeviceLabel(_source(id));
  }

  String accountDeviceLabel(AccountDevice? source) {
    if (source == null) return directoryReady ? '已移除的设备' : '远端设备';
    final others = accountDevices.where(
      (d) => d.id != source.id && d.name == source.name,
    );
    if (source.name != '本机' && source.name != device && others.isEmpty) {
      return source.name;
    }
    var length = source.id.length.clamp(0, 6);
    while (length < source.id.length &&
        others.any((d) => d.id.startsWith(source.id.substring(0, length)))) {
      length++;
    }
    final suffix = source.id.substring(0, length);
    return '${source.name} · $suffix';
  }

  bool memberOnline(String id) {
    if (!online) return false;
    if (id.startsWith('remote/')) {
      return directoryReady && _source(id)?.reachable() == true;
    }
    final agent = findAgent(id);
    if (agent != null && agent.harnessId.isNotEmpty && !agentReady(agent)) {
      return false;
    }
    return group?.homeDeviceId.isNotEmpty != true ||
        findAgent(id)?.hiddenFromAccount == false;
  }

  // Only a known member of a fresh directory can receive queued work.
  // Editing settings and delegating access still require a live device.
  bool canAddressMember(String id) =>
      memberOnline(id) ||
      (book.deviceOnly &&
          directoryReady &&
          id.startsWith('remote/') &&
          _source(id) != null);

  String memberStatus(String id, {bool showHostBusy = true}) {
    if (id.startsWith('remote/') && online) {
      if (!directoryReady) return '待同步';
      final device = _source(id);
      if (device?.sleeping() == true) return '休眠';
      if (showHostBusy &&
          device?.reachable() == true &&
          device?.activity == DeviceActivity.ACTIVITY_BUSY) {
        return '忙碌';
      }
    }
    return memberOnline(id) ? '在线' : '离线';
  }

  GroupTransfer? get transfer =>
      selected.startsWith('group/') &&
          selected == book.thread &&
          book.hasTransfer()
      ? book.transfer
      : null;
  bool get transferPending => transfer != null && !transfer!.expired;

  List<AccountDevice> get transferCandidates {
    final g = group;
    if (g == null ||
        g.homeDeviceId.isEmpty ||
        g.homeDeviceId != localDeviceId ||
        g.archived ||
        !book.supportsGroupTransfer) {
      return const [];
    }
    final ids = {for (final a in g.participants) a.deviceId, ...g.controllers}
      ..remove(localDeviceId);
    return accountDevices.where((d) => ids.contains(d.id)).toList();
  }

  String get transferBlocker {
    final g = group;
    if (g == null ||
        g.archived ||
        !book.supportsGroupTransfer ||
        g.homeDeviceId.isEmpty ||
        isGroupGuest) {
      return '只能从当前调度设备发起转交';
    }
    if (transferPending) return '正在转交群调度';
    if (generating || goalActive || review != null) return '请先结束当前回复、目标或资料审核';
    final result = goal;
    if (result != null &&
        result.groupRevision == g.revision &&
        result.state == GoalState.GOAL_SUCCEEDED &&
        result.editions.isNotEmpty &&
        !result.accepted) {
      return '请先验收本次成果';
    }
    final ids = {for (final a in g.participants) a.deviceId, ...g.controllers}
      ..remove(localDeviceId);
    if (ids.isEmpty) return '请先邀请另一台设备加入群聊';
    if (!directoryReady ||
        transferCandidates.length != ids.length ||
        transferCandidates.any((d) => !d.reachable())) {
      return '请等待群内所有设备在线';
    }
    return '';
  }

  Future<bool> transferGroup(String thread, int revision, String id) {
    if (selected != thread ||
        !ready ||
        group?.revision != revision ||
        transferBlocker.isNotEmpty ||
        !transferCandidates.any((d) => d.id == id)) {
      return Future.value(false);
    }
    final cmd = ConversationCommand(
      action: ConversationAction.TRANSFER_GROUP,
      thread: thread,
      groupRevision: revision,
      target: id,
    );
    return _change(() => client.request(cmd));
  }

  bool get isGroupGuest =>
      group != null &&
      group!.homeDeviceId.isNotEmpty &&
      group!.homeDeviceId != localDeviceId;
  bool mayEditGroup(ChatGroup value) =>
      !value.archived &&
      (value.id != group?.id || !transferPending) &&
      (value.homeDeviceId.isEmpty ||
          (directoryReady && value.homeDeviceId == localDeviceId));
  bool get canEditGroup => group != null && mayEditGroup(group!);
  String groupIcon(ChatGroup value) => const [
    'ideas',
    'reading',
    'weekly',
  ][value.id.isEmpty ? 0 : value.id.codeUnitAt(0) % 3];
  String groupOrigin(ChatGroup value) {
    if (value.archived) return '已归档';
    if (value.homeDeviceId.isEmpty) return '本机群组';
    final count = {
      value.homeDeviceId,
      ...value.participants.map((p) => p.deviceId),
      ...value.controllers,
    }.length;
    if (count < 2) return '本机群组';
    return '$count 台设备';
  }

  AccountDevice? get groupHome =>
      accountDevices.where((d) => d.id == group?.homeDeviceId).firstOrNull;

  String get groupPauseReason {
    if (group?.archived == true) return '此群已归档，不能继续发送';
    if (!online) return '本机 Harness 未连接，草稿会暂存在窗口中';
    if (!directoryReady) return '设备目录重连中，草稿会保留，恢复后请手动发送';
    if (transferPending) return '群调度交接中，发言与新目标已暂停，草稿会保留';
    final host = groupHome;
    if (host == null) return '暂时找不到调度设备，发言与新目标已暂停';
    final reason = host.sleeping() ? '已报告休眠' : '离线';
    if (isGroupGuest && book.deviceOnly && !host.reachable()) {
      return '调度设备「${accountDeviceLabel(host)}」$reason，发送后仅在本机排队，5 分钟后超时';
    }
    return '调度设备「${accountDeviceLabel(host)}」$reason，发言与新目标已暂停，草稿会保留';
  }

  bool get canPostGroup =>
      group != null &&
      !transferPending &&
      !group!.archived &&
      online &&
      (group!.homeDeviceId.isEmpty || directoryReady) &&
      (!isGroupGuest ||
          groupHome?.reachable() == true ||
          (book.deviceOnly && groupHome != null));
  bool get canCreateGroup =>
      book.agents.isNotEmpty ||
      (directoryReady && accountDevices.any((d) => d.agents.isNotEmpty));
  String get device => session.view?.device.name.isNotEmpty == true
      ? session.view!.device.name
      : '本机';
  String get draft =>
      _drafts[selected] ?? (book.thread == selected ? book.draft : '');
  bool get online =>
      session.online && session.view?.capabilities.conversations == true;
  bool get generating => selected.isNotEmpty && selected == book.busyThread;
  bool get ready => loaded && online && !reading && !saving;
  bool agentReady(ChatAgent? value) =>
      value != null && value.harnessId.isNotEmpty
      ? session.supportsInference &&
            online &&
            book.availableHarnesses.contains(value.harnessId)
      : modelReady(value?.backend);

  bool modelReady(ChatBackend? backend) {
    if (!session.supportsInference || !online) return false;
    return switch (backend) {
      ChatBackend.DEVICE_GGUF =>
        session.view?.localModel.stage == InstallStage.READY,
      ChatBackend.DEVICE_API => session.view?.apiReady ?? false,
      _ => session.ready,
    };
  }

  int? get goalRevision => agent?.revision ?? group?.revision;
  bool get isDirectGoal => agent != null || isDirectGoalGroup;
  bool get canPostGoal =>
      agent != null ? online && session.supportsInference : canPostGroup;

  ChatGoal? get goal =>
      (agent != null || selected.startsWith('group/')) &&
          book.thread == selected &&
          book.hasGoal()
      ? book.goal
      : null;
  GoalReview? get review =>
      selected.startsWith('group/') &&
          book.thread == selected &&
          book.hasReview()
      ? book.review
      : null;

  bool get goalActive => goal?.state == GoalState.GOAL_ACTIVE;
  bool get canPrepareGoal =>
      group != null && book.supportsGoalReview && !isGroupGuest && canStartGoal;

  GroupMemory? get groupMemory =>
      selected.startsWith('group/') &&
          book.thread == selected &&
          book.supportsGoalReview &&
          book.hasGroupMemory() &&
          group?.archived == false &&
          !isGroupGuest &&
          book.groupMemory.groupRevision == group?.revision
      ? book.groupMemory
      : null;

  Future<bool> saveGroupMemory(String thread, GroupMemory base, String text) {
    if (thread != selected ||
        groupMemory != base ||
        !canEditGroup ||
        goalActive) {
      error = '群成员或共享记忆已变化，请重新核对。';
      return Future.value(false);
    }
    final edit = base.deepCopy()..text = text.trim();
    return _change(
      () => client.request(
        ConversationCommand(
          thread: thread,
          action: ConversationAction.SET_GROUP_MEMORY,
          groupMemory: edit,
        ),
      ),
    );
  }

  GroupMemoView? get groupMemo =>
      selected.startsWith('group/') &&
          book.thread == selected &&
          book.supportsMemo &&
          book.hasGroupMemo() &&
          group?.archived == false
      ? book.groupMemo
      : null;

  Future<bool> setMemoEnabled(bool enabled) {
    final thread = selected;
    if (groupMemo == null) return Future.value(false);
    return _change(
      () => client.request(
        ConversationCommand(
          action: ConversationAction.SET_GROUP_MEMO_ENABLED,
          thread: thread,
          memoEnabled: enabled,
        ),
      ),
    );
  }

  DeviceToolPermission? _deviceToolPermission;

  AgentToolPolicy? get toolPolicy =>
      book.hasToolPolicy() ? book.toolPolicy : null;
  bool get supportsAgentTools => book.supportsAgentTools;
  DeviceToolPermission? get toolPermission =>
      _deviceToolPermission ??
      (book.hasToolPermission() ? book.toolPermission : null);

  Future<bool> decideTool(String id, {required bool approve}) {
    if (id.isEmpty ||
        !book.hasToolApproval() ||
        book.toolApproval.id != id ||
        selected != book.thread) {
      return Future.value(false);
    }
    final thread = selected;
    return _change(
      () => client.request(
        ConversationCommand(
          action: ConversationAction.DECIDE_AGENT_TOOL,
          thread: thread,
          toolApprovalId: id,
          approveTool: approve,
        ),
      ),
    );
  }

  Future<bool> saveToolPolicy({
    List<int> directoryBookmark = const [],
    required AgentToolMode mode,
    required bool enabled,
    required bool allowShell,
    required bool allowWrite,
    required String rootDir,
    required String targetDeviceId,
  }) {
    final thread = selected;
    if (!thread.startsWith('agent/')) return Future.value(false);
    return _change(
      () => client.request(
        ConversationCommand(
          action: ConversationAction.SAVE_AGENT_TOOL_POLICY,
          thread: thread,
          agentDirectoryBookmark: directoryBookmark,
          toolPolicy: AgentToolPolicy(
            mode: mode,
            enabled: enabled,
            allowShell: allowShell,
            allowWrite: allowWrite,
            rootDir: rootDir,
            targetDeviceId: targetDeviceId,
          ),
        ),
      ),
    );
  }

  // Device-wide setting: its reply has thread == '', so never replace the
  // open conversation with it. Mirror setTaskSync's local-only merge.
  Future<bool> saveDeviceToolPermission({
    required bool allowRemote,
    required bool allowShell,
    required bool allowWrite,
    required String rootDir,
  }) async {
    if (!ready) return false;
    final generation = ++_generation;
    saving = true;
    error = '';
    _notify();
    try {
      final updated = await client.request(
        ConversationCommand(
          action: ConversationAction.SET_DEVICE_TOOL_PERMISSION,
          thread: '',
          toolPermission: DeviceToolPermission(
            allowRemote: allowRemote,
            allowShell: allowShell,
            allowWrite: allowWrite,
            rootDir: rootDir,
          ),
        ),
      );
      if (_disposed || generation != _generation) return false;
      if (updated.thread.isNotEmpty || !updated.hasToolPermission()) {
        error = '设备工具权限设置未确认，请重新查看。';
        return false;
      }
      _deviceToolPermission = updated.toolPermission;
      book.toolPermission = updated.toolPermission;
      return true;
    } catch (e) {
      if (generation == _generation) error = _message(e);
      return false;
    } finally {
      saving = false;
      _notify();
    }
  }

  Future<bool> saveMemoMain({required String text, required int baseRev}) {
    final thread = selected;
    if (groupMemo == null) return Future.value(false);
    return _change(
      () => client.request(
        ConversationCommand(
          action: ConversationAction.SAVE_GROUP_MEMO_MAIN,
          thread: thread,
          memoMain: GroupMemoMainEdit(text: text, baseRev: baseRev),
        ),
      ),
    );
  }

  Future<bool> saveMemoWork({
    String docId = '',
    String title = '',
    String status = '',
    String plan = '',
    String progress = '',
    String ownerAgent = '',
    int baseRev = 0,
    bool archived = false,
    String addComment = '',
    int linkSeq = 0,
  }) {
    final thread = selected;
    if (groupMemo == null) return Future.value(false);
    return _change(
      () => client.request(
        ConversationCommand(
          action: ConversationAction.SAVE_GROUP_MEMO_WORK,
          thread: thread,
          memoWork: GroupMemoWorkEdit(
            docId: docId,
            title: title,
            status: status,
            plan: plan,
            progress: progress,
            ownerAgent: ownerAgent,
            baseRev: baseRev,
            archived: archived,
            addComment: addComment,
            linkSeq: linkSeq,
          ),
        ),
      ),
    );
  }

  Future<GroupMemoWorkDetail?> readMemoDoc(String docId) async {
    final thread = selected;
    if (thread.isEmpty || _disposed) return null;
    try {
      final view = await client.request(
        ConversationCommand(
          action: ConversationAction.READ_GROUP_MEMO_DOC,
          thread: thread,
          memoDocId: docId,
        ),
      );
      if (_disposed || view.thread != thread) return null;
      if (!view.hasGroupMemo() && book.hasGroupMemo()) {
        view.groupMemo = book.groupMemo.deepCopy();
        view.supportsMemo = book.supportsMemo;
      }
      _accept(view);
      _notify();
      return view.hasMemoDocDetail() ? view.memoDocDetail : null;
    } catch (e) {
      error = _message(e);
      _notify();
      return null;
    }
  }

  Future<bool> prepareGoal(
    String objective,
    GoalOptions options, {
    InferenceRunLimits? limits,
    bool allowConsult = false,
  }) {
    final text = objective.trim();
    if (!canPrepareGoal ||
        (isDirectGoalGroup && (allowConsult || options.ask)) ||
        text.isEmpty ||
        text.runes.length > 600 ||
        (options.groupMemoryRevision != 0 &&
            (groupMemory?.revision != options.groupMemoryRevision ||
                groupMemory!.text.isEmpty)) ||
        (!options.ask &&
            !options.recall &&
            options.paths.isEmpty &&
            options.groupMemoryRevision == 0)) {
      return Future.value(false);
    }
    final cmd = ConversationCommand(
      action: ConversationAction.PREPARE_GOAL,
      thread: selected,
      text: text,
      goalOptions: options.deepCopy(),
      executionLimits: limits,
      allowConsult: allowConsult,
    );
    return _change(() => client.request(cmd));
  }

  Future<bool> approveGoal(
    String reviewId, {
    UiEvent? answer,
    required bool allowFiles,
    bool skipQuestions = false,
  }) {
    final current = review;
    if (current == null ||
        current.id != reviewId ||
        current.designing ||
        current.error.isNotEmpty ||
        isGroupGuest ||
        !canPostGroup ||
        goalActive ||
        generating ||
        group?.revision != current.groupRevision ||
        current.sources.isNotEmpty != allowFiles ||
        current.hasSurface() != (answer != null || skipQuestions) ||
        (skipQuestions && answer != null) ||
        (answer != null && answer.surfaceId != current.surface.id)) {
      return Future.value(false);
    }
    final cmd = ConversationCommand(
      action: ConversationAction.APPROVE_GOAL,
      thread: selected,
      goalId: reviewId,
      allowFiles: allowFiles,
      skipQuestions: skipQuestions,
      answer: answer?.deepCopy(),
    );
    return _change(() => client.request(cmd));
  }

  Future<bool> discardGoal(String reviewId) {
    if (review == null || review!.id != reviewId) return Future.value(false);
    final cmd = ConversationCommand(
      action: ConversationAction.DISCARD_GOAL,
      thread: selected,
      goalId: reviewId,
    );
    return _change(() => client.request(cmd));
  }

  bool get isDirectGoalGroup {
    final current = group;
    return current != null &&
        current.homeDeviceId.isEmpty &&
        current.controllers.isEmpty &&
        current.agentIds.length == 1 &&
        !current.agentIds.single.startsWith('remote/') &&
        findAgent(current.agentIds.single) != null;
  }

  bool get supportsGroupGoal =>
      isDirectGoalGroup || (group?.agentIds.length ?? 0) >= 2;

  bool get canStartGoal =>
      ready &&
      canPostGoal &&
      !generating &&
      !goalActive &&
      review == null &&
      (agent != null
          ? book.thread == selected && agentReady(agent)
          : supportsGroupGoal &&
                (session.supportsInference ||
                    (group!.homeDeviceId.isNotEmpty &&
                        group!.agentIds.every(
                          (id) => id.startsWith('remote/'),
                        ))) &&
                group!.agentIds.every(canAddressMember)) &&
      !book.messages.any((m) => m.state == ChatState.PUBLISHING);
  bool get canStopGoal => ready && goalActive && !isGroupGuest;

  final _goalRetries =
      <
        String,
        ({String text, String id, bool consult, InferenceRunLimits? limits})
      >{};
  Future<bool> startGoal(
    String objective, {
    bool allowConsult = false,
    InferenceRunLimits? limits,
  }) async {
    final text = objective.trim();
    if (!canStartGoal ||
        (isDirectGoal && allowConsult) ||
        text.isEmpty ||
        text.runes.length > 600) {
      return false;
    }
    final thread = selected;
    final last = _goalRetries[thread];
    final id =
        last != null &&
            last.text == text &&
            last.consult == allowConsult &&
            last.limits == limits
        ? last.id
        : client.newId();
    _goalRetries[thread] = (
      text: text,
      id: id,
      consult: allowConsult,
      limits: limits?.deepCopy(),
    );
    final saved = await _change(
      () => client.request(
        ConversationCommand(
          action: ConversationAction.START_GOAL,
          executionLimits: limits,
          allowConsult: allowConsult,
          thread: thread,
          text: text,
        ),
        id: id,
      ),
    );
    if (saved) _goalRetries.remove(thread);
    return saved;
  }

  Future<ChatGoal?> openResult(ChatMessage message) async {
    final thread = selected;
    if (goalRevision == null ||
        message.resultGoalId.isEmpty ||
        message.resultVersion < 1) {
      return null;
    }
    final result = await readGroupResult(message.resultGoalId);
    if (_disposed ||
        selected != thread ||
        result == null ||
        result.id != message.resultGoalId ||
        message.resultVersion > result.editions.length ||
        result.editions[message.resultVersion - 1].body != message.text) {
      return null;
    }
    return result;
  }

  Future<ChatGoal?> readGroupResult(String id) async {
    final thread = selected;
    if (_disposed || goalRevision == null || id.isEmpty) return null;
    final revision = goalRevision;
    ChatGoal? result = goal;
    if (result?.id != id) {
      try {
        final view = await client.request(
          ConversationCommand(
            action: ConversationAction.READ_CHAT,
            thread: thread,
            goalId: id,
            visibleThrough: 0,
          ),
        );
        result = view.hasGoal() ? view.goal : null;
      } catch (_) {
        return null;
      }
    }
    if (_disposed ||
        selected != thread ||
        goalRevision != revision ||
        result?.id != id) {
      return null;
    }
    return result;
  }

  bool canDecideGoal(String thread, String id, int version) {
    final current = goal;
    return ready &&
        canPostGoal &&
        !generating &&
        review == null &&
        thread == selected &&
        current != null &&
        current.id == id &&
        current.state == GoalState.GOAL_SUCCEEDED &&
        !current.accepted &&
        version > 0 &&
        version == current.editions.length &&
        current.editions.last.body.isNotEmpty &&
        current.groupRevision == goalRevision &&
        !book.messages.any((m) => m.state == ChatState.PUBLISHING);
  }

  Future<bool> decideGoal(
    String thread,
    String id,
    int version, {
    String? request,
  }) {
    if (!canDecideGoal(thread, id, version) ||
        (request != null &&
            (version >= 6 ||
                request.trim().isEmpty ||
                request.trim().runes.length > 400))) {
      return Future.value(false);
    }
    final cmd = ConversationCommand(
      action: request == null
          ? ConversationAction.ACCEPT_GOAL
          : ConversationAction.REVISE_GOAL,
      thread: thread,
      goalId: id,
      goalVersion: version,
      text: request?.trim(),
    );
    return _change(() => client.request(cmd));
  }

  bool mayAdjust(ChatGoal current) =>
      book.supportsGoalControls &&
      !transferPending &&
      !isGroupGuest &&
      (agent != null || group?.archived == false) &&
      current.generation > 0 &&
      current.groupRevision == goalRevision &&
      current.resumes < 3 &&
      !current.accepted &&
      review == null &&
      (current.state == GoalState.GOAL_ACTIVE ||
          current.state == GoalState.GOAL_FAILED);

  Future<bool> adjustGoal(String thread, String id, GoalAdjustment change) {
    final current = goal;
    if (!ready ||
        current == null ||
        current.id != id ||
        selected != thread ||
        current.generation != change.generation ||
        !mayAdjust(current) ||
        (change.resume && (!canPostGoal || !change.confirmCost))) {
      return Future.value(false);
    }
    return _change(
      () => client.request(
        ConversationCommand(
          action: ConversationAction.ADJUST_GOAL,
          thread: thread,
          goalId: id,
          adjustment: change,
        ),
      ),
    );
  }

  Future<bool> cancelQueuedGoal(GroupInferenceSlot row) {
    if (!ready || !book.groupQueue.contains(row)) return Future.value(false);
    final current = selected;
    return _change(() async {
      await client.request(
        ConversationCommand(
          action: ConversationAction.STOP_GOAL,
          thread: row.thread,
          goalId: row.goalId,
          goalVersion: row.generation,
        ),
      );
      return client.read(current);
    });
  }

  Future<bool> stopGoal() {
    if (!canStopGoal) return Future.value(false);
    final cmd = ConversationCommand(
      action: ConversationAction.STOP_GOAL,
      thread: selected,
      goalId: goal!.id,
      goalVersion: goal!.generation,
    );
    return _change(() => client.request(cmd));
  }

  final older = <ChatMessage>[];
  bool loadingMore = false;
  bool hasMore = false;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _syncConnection() {
    if (online != _connected) {
      _connected = online;
      if (online) {
        unawaited(select(selected, publish: false));
      } else {
        _generation++;
        _poll?.cancel();
        _directoryTimer?.cancel();
        _directoryTimer = null;
        _pauseDirectory();
        reading = false;
      }
    }
    _notify();
  }

  String _message(Object e) =>
      e is ChatFailure ? e.message : '本机服务未确认这次操作，请检查连接后重试。';

  void clearError() {
    error = '';
    _notify();
  }

  void _accept(ConversationView next) {
    _acceptDirectory(next);
    // A new reply can shift the newest page by two rows. Preserve the
    // boundary with any older pages already loaded in this window.
    if (older.isNotEmpty &&
        next.thread == book.thread &&
        next.messages.isNotEmpty) {
      final boundary = next.messages.first.sequence;
      older.addAll(book.messages.where((m) => m.sequence < boundary));
    }
    final choice = _selectedFacts;
    if (choice != null &&
        (book.thread != next.thread ||
            next.facts.revision != choice.revision ||
            next.facts.recipient.binding != choice.recipient ||
            next.agents
                    .where((a) => 'agent/${a.id}' == next.thread)
                    .firstOrNull
                    ?.revision !=
                choice.agentRevision)) {
      _selectedFacts = null;
    }
    if (next.hasToolPermission()) {
      _deviceToolPermission = next.toolPermission;
    }
    book = next;
    loaded = true;
    if (older.isEmpty) hasMore = next.hasMore;
    _poll?.cancel();
    if ((next.pending != 0 ||
            (goalActive && !goal!.paused) ||
            review?.designing == true) &&
        online &&
        !_disposed) {
      _poll = Timer(const Duration(milliseconds: 400), _updateReply);
    }
  }

  void _acceptDirectory(ConversationView view) {
    if (!view.hasAccountDirectory() || _disposed) return;
    _directory = view.accountDirectory;
    if (_removed.isNotEmpty) {
      _directory = _directory!.deepCopy()
        ..devices.removeWhere((d) => _removed.contains(d.id));
    }
    if (directory != null &&
        _directory!.ready &&
        localDeviceId.isNotEmpty &&
        _publishedId != localDeviceId &&
        (_retryPublish == null || DateTime.now().isAfter(_retryPublish!))) {
      unawaited(_publish(localDeviceId));
    }
    _directoryTimer ??= Timer.periodic(
      const Duration(seconds: 3),
      (_) => unawaited(refreshDirectory()),
    );
  }

  void _pauseDirectory() {
    if (_directory == null || _directory!.syncPaused) return;
    _directory = _directory!.deepCopy()
      ..ready = false
      ..syncPaused = true;
    for (final device in accountDevices) {
      device.online = false;
    }
  }

  // Only read the authenticated Host's local snapshot. Reading the empty
  // thread neither moves the selection nor clears unread messages.
  Future<void> refreshDirectory() async {
    if (!ready || _disposed || _readingDirectory || book.pending != 0) return;
    final generation = _generation;
    _readingDirectory = true;
    try {
      final next = await client.read('');
      if (_disposed || !online || generation != _generation) return;
      // A different device may have changed a local Agent while its
      // conversation is open. Refresh the list without replacing the draft.
      if (next.hasChatResume() &&
          next.chatResume.selectionVersion.isNotEmpty &&
          next.chatResume.selectionVersion !=
              book.chatResume.selectionVersion &&
          !next.chatResume.conflicts.any((c) => c.kind == 'selection') &&
          next.lastThread.isNotEmpty &&
          next.lastThread != selected &&
          selected.isNotEmpty &&
          draft.isEmpty &&
          !_drafts.containsKey(selected) &&
          !saving) {
        await select(next.lastThread, publish: false);
        return;
      }
      if (next.hasChatResume() &&
          next.chatResume.stateVersion != book.chatResume.stateVersion &&
          selected.isNotEmpty) {
        final refreshed = await _preview(selected, catalog: next);
        if (_disposed || generation != _generation || saving) return;
        _accept(refreshed);
        _notify();
      }
      final syncChanged =
          book.hasTaskSync() != next.hasTaskSync() ||
          book.taskSync != next.taskSync ||
          book.hasTaskCopies() != next.hasTaskCopies() ||
          book.taskCopies != next.taskCopies;
      if (syncChanged) {
        _applyCopyState(next);
        if (next.hasTaskSync()) {
          book.taskSync = next.taskSync;
        } else {
          book.clearTaskSync();
        }
      }
      final modelsChanged =
          book.hasModelOptions() != next.hasModelOptions() ||
          book.modelOptions != next.modelOptions;
      if (modelsChanged) {
        if (next.hasModelOptions()) {
          book.modelOptions = next.modelOptions;
        } else {
          book.clearModelOptions();
        }
      }
      final adaptersChanged =
          book.harnessCount != next.harnessCount ||
          !listEquals(book.availableHarnesses, next.availableHarnesses);
      if (adaptersChanged) {
        book.harnessCount = next.harnessCount;
        book.availableHarnesses
          ..clear()
          ..addAll(next.availableHarnesses);
      }
      final agentsChanged = !listEquals(book.agents, next.agents);
      if (agentsChanged) {
        book.agents
          ..clear()
          ..addAll(next.agents);
      }
      final groupsChanged = !listEquals(book.groups, next.groups);
      if (groupsChanged) {
        book.groups
          ..clear()
          ..addAll(next.groups);
        book.groupTails
          ..clear()
          ..addAll(next.groupTails);
      }
      final unreadChanged = !mapEquals(book.unread, next.unread);
      if (unreadChanged) {
        book.unread
          ..clear()
          ..addAll(next.unread);
      }
      final selectedTailChanged =
          next.groupTails[selected] != book.groupTails[selected];
      final tailsChanged = !mapEquals(book.groupTails, next.groupTails);
      if (tailsChanged) {
        book.groupTails
          ..clear()
          ..addAll(next.groupTails);
      }
      final permissionChanged =
          next.hasToolPermission() &&
          (!book.hasToolPermission() ||
              book.toolPermission != next.toolPermission);
      if (permissionChanged) {
        _deviceToolPermission = next.toolPermission;
        book.toolPermission = next.toolPermission;
      }
      if (syncChanged ||
          adaptersChanged ||
          modelsChanged ||
          agentsChanged ||
          groupsChanged ||
          unreadChanged ||
          tailsChanged ||
          permissionChanged ||
          (next.hasAccountDirectory() && next.accountDirectory != _directory)) {
        _acceptDirectory(next);
        _notify();
      }
      if (selected.startsWith('group/') &&
          (groupsChanged ||
              transferPending ||
              review != null ||
              selectedTailChanged ||
              (next.unread[selected] ?? 0) > 0 ||
              book.messages.any((m) => m.state == ChatState.PUBLISHING))) {
        await _updateReply();
      }
    } catch (_) {
      // A stale directory is never proof of connectivity.
      if (_disposed || generation != _generation) return;
      if (hasDirectory && !directoryPaused) {
        _pauseDirectory();
        _notify();
      }
    } finally {
      _readingDirectory = false;
    }
  }

  Future<ConversationView> _preview(
    String thread, {
    ConversationView? catalog,
  }) => client.read(
    thread,
    preserveSelection: (catalog ?? book).hasChatResume(),
    visibleThrough: (catalog ?? book).groupTails.containsKey(thread) ? 0 : null,
  );

  /// Called after layout, only when the foreground pane shows the newest row.
  /// Never acknowledge a later arrival, or replace another selection's draft.
  Future<void> confirmVisible(String thread, int tail) async {
    final mark = (thread, tail);
    if (_disposed ||
        !ready ||
        selected != thread ||
        book.thread != thread ||
        tail == 0 ||
        book.groupTails[thread] != tail ||
        book.messages.lastOrNull?.sequence != tail ||
        (_lastVisible == mark && (book.unread[thread] ?? 0) == 0) ||
        !_acknowledging.add(mark)) {
      return;
    }
    final generation = _generation;
    try {
      final next = await client.read(thread, visibleThrough: tail);
      if (_disposed ||
          _generation != generation ||
          selected != thread ||
          book.groupTails[thread] != tail) {
        return;
      }
      // A racing post causes the Host to leave the newer page unread.
      // Only the regular refresh path may replace a transcript.
      if (next.groupTails[thread] == tail && !next.unread.containsKey(thread)) {
        _lastVisible = mark;
        if (book.unread.remove(thread) != null) _notify();
      }
    } on Object {
      // Failed reads stay unread. A later foreground refresh retries.
    } finally {
      _acknowledging.remove(mark);
    }
  }

  Future<void> _updateReply() async {
    if (_disposed || !online || !loaded) return;
    if (saving || reading) {
      _poll = Timer(const Duration(milliseconds: 400), _updateReply);
      return;
    }
    final generation = _generation;
    try {
      final next = await _preview(selected);
      if (_generation != generation || saving || _disposed) return;
      _accept(next);
    } catch (e) {
      if (_generation != generation || _disposed) return;
      error = _message(e);
      _poll = Timer(const Duration(seconds: 2), _updateReply);
    }
    _notify();
  }

  void editDraft(String text) {
    if (selected.isEmpty) return;
    if (book.hasChatResume()) {
      _draftBases.putIfAbsent(selected, () => book.chatResume.draftBase);
    }
    _drafts[selected] = text;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 400), flushDraft);
  }

  Future<void> flushDraft() {
    _draftTimer?.cancel();
    final thread = selected;
    final text = _drafts[thread];
    if (text == null || !online || thread.isEmpty) return _draftQueue;
    _draftQueue = _draftQueue.then((_) async {
      try {
        final base = _draftBases[thread];
        final saved = await client.draft(thread, text, base: base);
        if (_disposed) return;
        if (saved.hasChatResume()) {
          _draftBases[thread] = saved.chatResume.draftBase;
          if (book.thread == thread) book.chatResume = saved.chatResume;
        }
        if (_drafts[thread] == text) {
          if (book.thread == thread) book.draft = text;
          _drafts.remove(thread);
          _draftBases.remove(thread);
        }
        if (book.thread == thread && saved.hasChatResume()) _notify();
      } catch (e) {
        if (_disposed) return;
        error = '草稿暂未保存。${_message(e)}';
        _notify();
      }
    });
    return _draftQueue;
  }

  Future<void> restoreSelection() async {
    if (!ready || _drafts.containsKey(selected)) return;
    final generation = _generation;
    late final ConversationView next;
    try {
      next = await client.read('');
    } on Object {
      return;
    }
    if (_disposed ||
        _generation != generation ||
        !next.hasChatResume() ||
        next.lastThread.isEmpty ||
        next.chatResume.conflicts.any((c) => c.kind == 'selection')) {
      return;
    }
    if (next.lastThread != selected) {
      await select(next.lastThread, publish: false);
    }
  }

  Future<bool> changeResume(ResumeEdit edit, {String? thread}) {
    final target = thread ?? selected;
    return _change(() async {
      await client.request(
        ConversationCommand(
          action: ConversationAction.UPDATE_CHAT_RESUME,
          thread: target,
          resumeEdit: edit,
        ),
      );
      return _preview(selected);
    });
  }

  Future<void> recordPosition(String thread, int sequence) async {
    if (!ready || !book.hasChatResume() || selected != thread) return;
    try {
      await client.request(
        ConversationCommand(
          action: ConversationAction.UPDATE_CHAT_RESUME,
          thread: thread,
          resumeEdit: ResumeEdit(operation: 'position', message: sequence),
        ),
      );
    } on Object {
      /* Local scroll remains usable offline. */
    }
  }

  Future<void> select(String thread, {bool publish = true}) async {
    if (_disposed || !online) return;
    final generation = ++_generation;
    final previous = flushDraft();
    if (thread != selected) _selectedFacts = null;
    selected = thread;
    reading = true;
    error = '';
    older.clear();
    hasMore = false;
    _notify();
    try {
      await previous;
      if (generation != _generation || _disposed) return;
      var next = await _preview(thread);
      if (generation != _generation || _disposed) return;
      if (thread.isEmpty &&
          (next.agents.isNotEmpty ||
              next.groups.isNotEmpty ||
              next.lastThread.startsWith('remote/'))) {
        final last = next.lastThread;
        selected =
            next.agents.any((a) => 'agent/${a.id}' == last) ||
                next.groups.any((g) => 'group/${g.id}' == last) ||
                last.startsWith('remote/')
            ? last
            : next.agents.isNotEmpty
            ? 'agent/${next.agents.first.id}'
            : 'group/${next.groups.first.id}';
        next = await _preview(selected, catalog: next);
      }
      if (generation != _generation || _disposed) return;
      if (publish && thread.isNotEmpty && next.hasChatResume()) {
        next = await client.request(
          ConversationCommand(
            action: ConversationAction.UPDATE_CHAT_RESUME,
            thread: thread,
            resumeEdit: ResumeEdit(operation: 'select'),
          ),
        );
        if (generation != _generation || _disposed) return;
      }
      _accept(next);
    } catch (e) {
      if (generation == _generation) error = _message(e);
    } finally {
      if (generation == _generation) {
        reading = false;
        _notify();
      }
    }
  }

  Future<void> earlier() async {
    if (!ready || loadingMore || !hasMore) return;
    final generation = _generation;
    final cursor = (older.isEmpty ? book.messages.first : older.first).sequence;
    loadingMore = true;
    _notify();
    try {
      final page = await client.read(selected, before: cursor);
      if (generation != _generation || _disposed) return;
      older.insertAll(0, page.messages);
      hasMore = page.hasMore;
    } catch (e) {
      if (generation == _generation) error = _message(e);
    } finally {
      loadingMore = false;
      _notify();
    }
  }

  Future<bool> _change(
    Future<ConversationView> Function() action, {
    String? after,
    void Function(Object)? onFailure,
  }) async {
    if (!ready) return false;
    final generation = ++_generation;
    saving = true;
    error = '';
    _notify();
    try {
      await flushDraft();
      if (generation != _generation || _disposed) return false;
      final next = await action();
      if (generation != _generation || _disposed) return false;
      if (after != null && after != selected) {
        selected = after;
        older.clear();
      }
      _accept(next);
      return true;
    } catch (e) {
      if (generation == _generation) {
        if (onFailure == null) {
          error = _message(e);
        } else {
          onFailure(e);
        }
      }
      if ((book.pending != 0 ||
              (goalActive && !goal!.paused) ||
              review != null) &&
          !_disposed) {
        _poll?.cancel();
        _poll = Timer(const Duration(seconds: 1), _updateReply);
      }
      return false;
    } finally {
      saving = false;
      _notify();
    }
  }

  void _applyCopyState(ConversationView next) {
    if (next.hasTaskCopies()) {
      book.taskCopies = next.taskCopies;
    } else {
      book.clearTaskCopies();
    }
  }

  /// Only the initial request can mutate data. Wait for its receipt via
  /// read-only snapshots, preserving the current conversation and drafts.
  Future<ConversationView> taskCopies(
    TaskSyncPolicy shown, {
    String? reviewId,
  }) async {
    const stale = ChatFailure('设备或副本信息已变化，请重新核对。');
    if (_disposed ||
        !ready ||
        shown.enabled ||
        book.taskSync != shown ||
        !book.hasTaskCopies() ||
        book.taskCopies.pending ||
        (reviewId != null &&
            (reviewId.isEmpty || reviewId != book.taskCopies.reviewId))) {
      throw stale;
    }
    final requestId = client.newId();
    var next = await client.request(
      ConversationCommand(
        action: reviewId == null
            ? ConversationAction.CHECK_TASK_COPIES
            : ConversationAction.DELETE_TASK_COPIES,
        taskSync: shown.deepCopy(),
        copyReviewId: reviewId,
      ),
      id: requestId,
    );
    for (var i = 0; i < 92; i++) {
      if (_disposed ||
          !online ||
          !next.hasTaskCopies() ||
          next.taskCopies.requestId != requestId ||
          !next.hasTaskSync() ||
          next.taskSync.binding != shown.binding ||
          next.taskSync.enabled ||
          book.taskSync.binding != shown.binding ||
          book.taskSync.revision > next.taskSync.revision) {
        throw stale;
      }
      final result = next.taskCopies;
      if (i == 0 || !result.pending) {
        book.taskSync = next.taskSync;
        _applyCopyState(next);
        _notify();
      }
      if (!result.pending) {
        if (result.error.isNotEmpty) throw ChatFailure(result.error);
        if (result.deleted != (reviewId != null) ||
            result.recheckRequired ||
            (result.deleted && result.reviewId.isNotEmpty)) {
          throw stale;
        }
        return next;
      }
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (_disposed || !online || book.taskSync.binding != shown.binding) {
        throw stale;
      }
      next = await client.read('');
    }
    throw const ChatFailure('结果尚未确认，请稍后重新查看。');
  }

  Future<bool> setTaskSync(TaskSyncPolicy shown, bool enabled) async {
    if (!ready ||
        !book.hasTaskSync() ||
        !shown.deviceOnly ||
        book.taskSync != shown ||
        shown.enabled == enabled) {
      return false;
    }
    // Account-wide setting with no thread. Never flush, replace or
    // acknowledge an open chat just to update the privacy switch.
    final generation = ++_generation;
    saving = true;
    error = '';
    _notify();
    try {
      final updated = await client.request(
        ConversationCommand(
          action: ConversationAction.SET_TASK_SYNC,
          taskSync: shown.deepCopy()..enabled = enabled,
          confirmTaskUpload: enabled,
        ),
      );
      if (_disposed || generation != _generation) return false;
      if (!updated.hasTaskSync() ||
          updated.taskSync.binding != shown.binding ||
          updated.taskSync.revision <= shown.revision ||
          updated.taskSync.enabled != enabled) {
        error = '任务同步设置已变化，请重新查看。';
        return false;
      }
      book.taskSync = updated.taskSync;
      _applyCopyState(updated);
      return true;
    } catch (e) {
      if (generation == _generation) error = _message(e);
      return false;
    } finally {
      saving = false;
      _notify();
      if (!_disposed && generation == _generation) {
        if (book.pending != 0 || goalActive || review != null) {
          _poll?.cancel();
          _poll = Timer(const Duration(milliseconds: 400), _updateReply);
        }
        unawaited(refreshDirectory());
      }
    }
  }

  Future<bool> saveAgent(ChatAgent value) {
    final thread = 'agent/${value.id}';
    return _change(
      () => client.request(
        ConversationCommand(
          action: ConversationAction.SAVE_AGENT,
          editTuning: value.harnessId.isEmpty && book.hasModelOptions(),
          agent: value,
          thread: thread,
        ),
      ),
      after: thread,
    );
  }

  Future<bool> saveGroup(ChatGroup value) {
    final thread = 'group/${value.id}';
    return _change(
      () => client.request(
        ConversationCommand(
          action: ConversationAction.SAVE_GROUP,
          group: value,
          thread: thread,
        ),
      ),
      after: thread,
    );
  }

  Future<bool> savePreferences(ChatPreferences value) => _change(
    () => client.request(
      ConversationCommand(
        action: ConversationAction.SAVE_PREFERENCES,
        preferences: value,
        thread: selected,
      ),
    ),
  );

  FactBook? get privateFacts =>
      online &&
          selected == book.thread &&
          agent != null &&
          book.hasFacts() &&
          book.facts.hasRecipient() &&
          book.facts.recipient.binding.isNotEmpty &&
          book.facts.revision > 0
      ? book.facts
      : null;

  List<SavedFact> get selectedFacts =>
      privateFacts?.entries
          .where((f) => _selectedFacts?.ids.contains(f.id) == true)
          .toList() ??
      const [];

  bool chooseFacts(
    String thread,
    FactBook displayed,
    int agentRevision,
    Set<int> ids,
  ) {
    final current = privateFacts;
    if (!ready ||
        thread != selected ||
        current == null ||
        current.revision != displayed.revision ||
        current.recipient.binding != displayed.recipient.binding ||
        agent?.revision != agentRevision ||
        ids.length > 3 ||
        !ids.every((id) => current.entries.any((f) => f.id == id))) {
      return false;
    }
    _selectedFacts = ids.isEmpty
        ? null
        : FactSelection(
            revision: displayed.revision,
            agentRevision: agentRevision,
            recipient: displayed.recipient.binding,
            ids: ids.toList()..sort(),
          );
    _notify();
    return true;
  }

  void clearFacts() {
    _selectedFacts = null;
    _notify();
  }

  Future<ChatMessage?> readFactSource(
    String thread,
    int revision,
    int source,
  ) async {
    if (selected != thread || privateFacts?.revision != revision || !ready) {
      return null;
    }
    final snapshot = await client.request(
      ConversationCommand(
        action: ConversationAction.SOURCE_FACT,
        thread: thread,
        fact: FactEdit(revision: revision, source: source),
      ),
    );
    if (_disposed ||
        selected != thread ||
        privateFacts?.revision != revision ||
        snapshot.facts.revision != revision ||
        !snapshot.facts.hasOriginal() ||
        snapshot.facts.original.sequence != source) {
      return null;
    }
    return snapshot.facts.original;
  }

  Future<bool> changeFact(
    String thread,
    FactEdit edit, {
    bool remove = false,
  }) async {
    if (thread != selected ||
        privateFacts?.revision != edit.revision ||
        generating) {
      return false;
    }
    final cmd = ConversationCommand(
      action: remove
          ? ConversationAction.REMOVE_FACT
          : ConversationAction.SAVE_FACT,
      thread: thread,
      fact: edit,
    );
    return _change(() => client.request(cmd));
  }

  /// A citation is a separate user action. Keep the unfinished draft and any
  /// facts preselected for the ordinary composer out of the outgoing snapshot.
  CitationSelection? citationFor(ChatSearch query, ChatSearchHit hit) {
    if (!ready ||
        selected == query.thread ||
        selected != book.thread ||
        !book.supportsSearch ||
        query.thread != hit.thread ||
        query.source == 0 ||
        hit.message.sequence != query.source ||
        hit.citationStamp.length != 32 ||
        hit.citationText.isEmpty ||
        goalActive ||
        review != null ||
        generating) {
      return null;
    }
    final selection = CitationSelection(
      source: query.deepCopy(),
      stamp: hit.citationStamp,
    );
    if (group != null && canEditGroup && canPostGroup) {
      selection.revision = group!.revision;
    } else if (isRemote && remoteQueueable && remoteAgent != null) {
      selection.remote = remoteAgent!.deepCopy();
    } else if (agent != null && privateFacts != null) {
      selection.revision = agent!.revision;
      selection.recipient = privateFacts!.recipient.binding;
    } else {
      return null;
    }
    return selection;
  }

  Future<bool> sendCitation(
    String thread,
    ChatSearchHit hit,
    CitationSelection displayed,
    String id,
    void Function(Object) onFailure,
  ) async {
    if (selected != thread || citationFor(displayed.source, hit) != displayed) {
      onFailure(const ChatFailure('接收范围已变化，请重新预览。'));
      return false;
    }
    return _change(
      () => client.request(
        ConversationCommand(
          action: ConversationAction.SEND_CITATION,
          thread: thread,
          citation: displayed,
        ),
        id: id,
      ),
      onFailure: onFailure,
    );
  }

  Future<bool> send(String text, {String target = ''}) async {
    if (goalActive || (isRemote && !remoteQueueable)) return false;
    if (group != null &&
        (!canPostGroup || (target.isNotEmpty && !canAddressMember(target)))) {
      return false;
    }
    final thread = selected;
    final last = _retries[thread];
    final selection = _selectedFacts;
    if (selection != null &&
        (privateFacts == null ||
            selection.revision != privateFacts!.revision ||
            selection.agentRevision != agent?.revision ||
            selection.recipient != privateFacts!.recipient.binding)) {
      error = '本次选择的记忆已变更，请重新核对。';
      _notify();
      return false;
    }
    final id =
        last != null &&
            last.text == text &&
            last.target == target &&
            last.facts == selection
        ? last.id
        : client.newId();
    _retries[thread] = (text: text, target: target, id: id, facts: selection);
    final ok = await _change(
      () => client.send(thread, text, target: target, id: id, facts: selection),
    );
    if (ok) {
      _retries.remove(thread);
      _drafts.remove(thread);
      if (identical(selection, _selectedFacts) && selection != null) {
        _selectedFacts = null;
        _notify();
      }
      // Acknowledgement of a retried send may follow a draft save that
      // raced the original response. Clear only the acknowledged draft.
      if (book.thread == thread && book.draft.trim() == text) {
        editDraft('');
      }
    }
    return ok;
  }

  Future<bool> cancel() => _change(
    () => client.request(
      ConversationCommand(
        action: ConversationAction.CANCEL_REPLY,
        thread: selected,
        pending: book.pending,
      ),
    ),
  );

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _poll?.cancel();
    _directoryTimer?.cancel();
    _draftTimer?.cancel();
    unawaited(_subscription.cancel());
    super.dispose();
  }
}
