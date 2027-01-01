import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'controller.dart';
import 'devices.dart';

/// Activity in the selected group only. A Host can also be busy with other
/// groups, private conversations or tasks. None of that identifies an Agent.
enum MemberPhase {
  idle('空闲'),
  busy('忙碌'),
  assisting('等待协助'),
  waiting('等待回复'),
  queued('待协作'),
  syncing('待同步'),
  offline('离线'),
  sleeping('休眠'),
  unavailable('未开放'),
  archived('已归档');

  const MemberPhase(this.label);
  final String label;
}

typedef MemberActivity = ({MemberPhase phase, String detail});

/// A projection of information already available in this group. No network
/// request, inferred private work or persisted busy flag is involved.
class GroupActivity {
  GroupActivity(this.state, {int? at})
    : now = at ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;

  final WorkspaceController state;
  final int now;
  ChatGroup get group => state.group!;
  bool get shared => group.homeDeviceId.isNotEmpty;

  AccountDevice? device(String id) =>
      state.accountDevices.where((d) => d.id == id).firstOrNull;

  String deviceId(String member) {
    if (!member.startsWith('remote/')) return state.localDeviceId;
    final profile = group.participants
        .where((a) => 'remote/${a.id}' == member)
        .firstOrNull;
    return profile?.deviceId ??
        state.accountDevices
            .where((d) => d.agents.any((a) => 'remote/${a.id}' == member))
            .firstOrNull
            ?.id ??
        'unknown/$member';
  }

  bool get homeUnavailable =>
      shared &&
      (!state.directoryReady ||
          (state.isGroupGuest &&
              device(group.homeDeviceId)?.reachable(now) != true));

  bool _expired(int limit) => limit > 0 && now >= limit;

  int? get nextExpiry {
    if (group.archived) return null;
    int? next;
    void consider(int? limit) {
      if (limit != null && limit > now && (next == null || limit < next!)) {
        next = limit;
      }
    }

    if (shared) {
      final hosts = {
        group.homeDeviceId,
        ...group.agentIds.map(deviceId),
        ...group.controllers,
      };
      for (final d in state.accountDevices.where((d) => hosts.contains(d.id))) {
        consider(d.presenceExpiresAt);
      }
    }
    consider(state.review?.expires);
    if (state.goalActive) consider(state.goal?.deadline);
    final row = _reply;
    if (row != null &&
        (row.target.isNotEmpty || row.state == ChatState.REMOTE_PENDING)) {
      consider(row.created + 300);
    }
    return next;
  }

  ChatMessage? get _reply {
    final messages = state.book.messages;
    return messages
            .where((m) => m.sequence == state.book.pending && m.sequence > 0)
            .firstOrNull ??
        messages.lastOrNull;
  }

  bool get goalNeedsSync {
    final goal = state.goal;
    if (goal == null || goal.paused || goal.state != GoalState.GOAL_ACTIVE) {
      return false;
    }
    if (_expired(goal.deadline)) return true;
    if (state.group == null || !shared) return false;
    if (homeUnavailable || group.archived) return true;
    if (goal.generation > 0) {
      return goal.steps.indexed
          .where((pair) => pair.$2.pendingSeq != 0)
          .any((pair) => _unavailable(_actor(goal, pair.$1)) != null);
    }
    final step = goal.steps.elementAtOrNull(goal.current);
    return step == null || _unavailable(step.memberId) != null;
  }

  MemberPhase? _unavailable(String id) {
    if (group.archived) return MemberPhase.archived;
    if (!state.online) return MemberPhase.offline;
    if (shared && !state.directoryReady) return MemberPhase.syncing;
    if (id.startsWith('remote/')) {
      final host = device(deviceId(id));
      if (host?.sleeping(now) == true) return MemberPhase.sleeping;
      if (host == null || !host.reachable(now)) return MemberPhase.offline;
      if (!host.agents.any((a) => 'remote/${a.id}' == id)) {
        return MemberPhase.unavailable;
      }
    } else if (!state.memberOnline(id) || state.findAgent(id) == null) {
      return MemberPhase.unavailable;
    }
    if (homeUnavailable) return MemberPhase.syncing;
    return null;
  }

  String _actor(ChatGoal goal, int index) {
    if (goal.hasConsultation() &&
        goal.consultation.asker == index &&
        goal.consultation.answerSeq == 0) {
      return goal.consultation.helperId;
    }
    return goal.steps[index].memberId;
  }

  MemberActivity member(String id) {
    final blocked = _unavailable(id);
    if (blocked != null) return (phase: blocked, detail: '');
    const sync = (phase: MemberPhase.syncing, detail: '');
    const idle = (phase: MemberPhase.idle, detail: '');
    if (state.book.thread != state.selected) return sync;
    final review = state.review;
    if (review != null &&
        !state.isGroupGuest &&
        !review.designing &&
        review.error.isEmpty &&
        review.groupRevision == group.revision &&
        !_expired(review.expires) &&
        id == group.lead) {
      return (phase: MemberPhase.assisting, detail: '等你确认目标');
    }
    final goal = state.goal;
    if (goal != null && goal.state == GoalState.GOAL_ACTIVE) {
      if (goal.paused) return (phase: MemberPhase.queued, detail: '协作已暂停');
      if (goalNeedsSync) return sync;
      if (goal.generation > 0) {
        final unfinished = goal.steps.indexed.where((p) => p.$2.resultSeq == 0);
        final active = unfinished.where((p) => p.$2.pendingSeq > 0);
        final mine = active.where((p) => _actor(goal, p.$1) == id).firstOrNull;
        if (mine != null) {
          final task = state.isDirectGoalGroup
              ? '直接交付'
              : mine.$2.memberId != id
              ? '回答同伴求助'
              : switch (mine.$2.role) {
                  GoalRole.GOAL_PLAN => '分配任务',
                  GoalRole.GOAL_SYNTHESIZE => '汇总成果',
                  _ => '执行分工',
                };
          return (phase: MemberPhase.busy, detail: task);
        }
        if (goal.hasConsultation() &&
            goal.consultation.answerSeq == 0 &&
            goal.steps.elementAtOrNull(goal.consultation.asker)?.memberId ==
                id) {
          return (phase: MemberPhase.assisting, detail: '等待同伴答复');
        }
        if (id == group.lead && active.isNotEmpty) {
          return (
            phase: MemberPhase.assisting,
            detail: active.length > 1
                ? '等待 ${active.length} 位成员交付'
                : '等待${active.first.$2.name}交付',
          );
        }
        if (unfinished.any((p) => p.$2.memberId == id)) {
          return (phase: MemberPhase.queued, detail: '');
        }
        return idle;
      }
      final current = goal.steps.elementAtOrNull(goal.current);
      if (current == null) return sync;
      if (current.memberId == id) {
        final task = state.isDirectGoalGroup
            ? '直接交付'
            : switch (current.role) {
                GoalRole.GOAL_PLAN => '分配任务',
                GoalRole.GOAL_SYNTHESIZE => '汇总成果',
                _ => '执行分工',
              };
        return (phase: MemberPhase.busy, detail: task);
      }
      if (group.lead == id && current.role == GoalRole.GOAL_CONTRIBUTE) {
        return (phase: MemberPhase.assisting, detail: '等待${current.name}交付');
      }
      if (goal.steps.skip(goal.current + 1).any((s) => s.memberId == id)) {
        return (phase: MemberPhase.queued, detail: '');
      }
      return idle;
    }
    // The ordering device holds the placeholder. A peer may only see a
    // committed @mention until the final reply is delivered.
    final row = _reply;
    if (row == null) return idle;
    if (row.author == id && row.state == ChatState.GENERATING) {
      return (phase: MemberPhase.busy, detail: '正在回复');
    }
    final awaiting =
        (row.author == id && row.state == ChatState.REMOTE_PENDING) ||
        (state.isGroupGuest &&
            row.state == ChatState.POSTED &&
            row.author.isEmpty &&
            row.target == id);
    if (!awaiting) return idle;
    if (row.created <= 0 ||
        now < row.created - 10 ||
        _expired(row.created + 300)) {
      return sync;
    }
    return (phase: MemberPhase.waiting, detail: '');
  }
}
