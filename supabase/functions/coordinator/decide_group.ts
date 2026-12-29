import type { Decision, GroupSnapshot, StepOp, TaskOp } from './types.ts';
import {
  RESERVED_KIND_PREFIXES,
  TERMINAL_TASK_STATUSES,
  ID_RE,
  KIND_RE,
  activeMember,
  fail,
  latestAttemptPerStep,
  makeCommit,
  newEvent,
  stepsAtEpoch,
  str,
  verifyAgentCaller,
  type DecideContext,
} from './decide_common.ts';

export function decideMessage(snap: GroupSnapshot, body: Record<string, unknown>, ctx: DecideContext): Decision {
  const senderKind = str(body.sender_kind, 'user');
  let kind = str(body.kind);
  let senderId = ctx.userId;
  let senderDeviceId: string | null = null;
  const payload = body.body && typeof body.body === 'object' && !Array.isArray(body.body)
    ? (body.body as Record<string, unknown>)
    : { text: str(body.text) };

  if (JSON.stringify(payload).length > 32768) return fail(400, 'BODY_TOO_LARGE', 'event body exceeds 32KB');

  if (senderKind === 'agent') {
    const auth = verifyAgentCaller(snap, body, ctx);
    if (!auth.ok) return auth;
    senderId = auth.agentId;
    senderDeviceId = auth.deviceId;
    kind = kind || 'agent.message';
    if (!kind.startsWith('agent.')) return fail(400, 'INVALID_KIND', 'agent messages must use an agent.* kind');
    const target = typeof payload.to === 'string' && payload.to ? payload.to : null;
    if (target && target !== 'user' && !activeMember(snap, target)) {
      return fail(400, 'TARGET_NOT_MEMBER', `recipient ${target} is not an active group member`);
    }
  } else if (senderKind === 'user') {
    kind = kind || 'user.message';
    if (RESERVED_KIND_PREFIXES.some((p) => kind.startsWith(p)) || !kind.startsWith('user.')) {
      return fail(400, 'INVALID_KIND', 'user message kind must start with user.');
    }
  } else {
    return fail(400, 'INVALID_SENDER_KIND', 'sender_kind must be user or agent');
  }

  if (!KIND_RE.test(kind)) return fail(400, 'INVALID_KIND', 'kind must be lowercase dotted identifier (max 40 chars)');

  const replyTo = str(body.reply_to) || null;
  if (replyTo && !ctx.replyEvent) return fail(404, 'REPLY_TO_NOT_FOUND', 'reply_to event_id not found in this group');

  return {
    ok: true,
    commit: makeCommit(snap, body, {
      event: newEvent(ctx, {
        task_id: str(body.task_id) || null,
        sender_kind: senderKind,
        sender_id: senderId,
        sender_device_id: senderDeviceId,
        kind,
        reply_to: replyTo,
        command_id: str(body.command_id) || null,
        body: payload,
      }),
    }),
  };
}

export function decideMembersUpdate(snap: GroupSnapshot, body: Record<string, unknown>, ctx: DecideContext): Decision {
  const add = Array.isArray(body.add) ? body.add : [];
  const remove = Array.isArray(body.remove) ? body.remove : [];
  if (!add.length && !remove.length) return fail(400, 'INVALID_INPUT', 'add or remove must be non-empty');

  const memberOps = [];
  for (const item of add) {
    const a = item as Record<string, unknown>;
    const agentId = str(a.agent_id);
    const hostDeviceId = str(a.host_device_id);
    if (!ID_RE.test(agentId) || !hostDeviceId) {
      return fail(400, 'INVALID_INPUT', 'each added member needs valid agent_id and host_device_id');
    }
    memberOps.push({ op: 'upsert' as const, agent_id: agentId, host_device_id: hostDeviceId, duty: str(a.duty, 'member') });
  }
  const removedSet = new Set<string>();
  for (const raw of remove) {
    const agentId = str(raw);
    if (!ID_RE.test(agentId)) return fail(400, 'INVALID_INPUT', 'invalid agent_id in remove');
    removedSet.add(agentId);
    memberOps.push({ op: 'remove' as const, agent_id: agentId });
  }

  const taskOps: TaskOp[] = [];
  const pausedTaskIds = new Set<string>();
  for (const t of snap.tasks) {
    if (!TERMINAL_TASK_STATUSES.includes(t.status) && t.status !== 'paused' && t.assignee_agent_id && removedSet.has(t.assignee_agent_id)) {
      taskOps.push({
        op: 'update',
        task_id: t.task_id,
        expected_revision: t.revision,
        patch: { status: 'paused', claimed_by_device_id: null, lease_expires_at: null },
      });
      pausedTaskIds.add(t.task_id);
    }
  }

  const stepOps: StepOp[] = [];
  for (const t of snap.tasks) {
    if (TERMINAL_TASK_STATUSES.includes(t.status)) continue;
    for (const s of latestAttemptPerStep(stepsAtEpoch(snap, t.task_id, t.epoch))) {
      if ((s.status !== 'assigned' && s.status !== 'running') || s.epoch !== t.epoch) continue;
      if (pausedTaskIds.has(t.task_id) || removedSet.has(s.assignee_agent_id)) {
        stepOps.push({
          op: 'update',
          task_id: t.task_id,
          step_id: s.step_id,
          epoch: s.epoch,
          attempt: s.attempt,
          expected_status: s.status,
          patch: { status: 'pending', claimed_by_device_id: null, lease_expires_at: null },
        });
      }
    }
  }

  return {
    ok: true,
    commit: makeCommit(snap, body, {
      bump_membership: true,
      member_ops: memberOps,
      task_ops: taskOps,
      ...(stepOps.length ? { step_ops: stepOps } : {}),
      event: newEvent(ctx, {
        sender_kind: 'system',
        sender_id: 'coordinator',
        kind: 'group.members_changed',
        command_id: str(body.command_id) || null,
        body: { add: add.map((x) => (x as Record<string, unknown>).agent_id), remove: [...removedSet] },
      }),
    }),
  };
}
