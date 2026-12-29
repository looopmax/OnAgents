import type { Decision, GroupSnapshot, StepOp, StepRow, TaskOp } from './types.ts';
import {
  ID_RE,
  activeMember,
  depsSatisfied,
  fail,
  findTask,
  latestAttemptPerStep,
  makeCommit,
  newEvent,
  stepsAcyclic,
  stepsAtEpoch,
  str,
  validLeaseTtl,
  verifyAgentCaller,
  type DecideContext,
} from './decide_common.ts';

export function decideTaskCreate(snap: GroupSnapshot, body: Record<string, unknown>, ctx: DecideContext): Decision {
  const taskId = str(body.task_id);
  const goal = str(body.goal);
  const acceptance = str(body.acceptance);
  const assignee = str(body.assignee_agent_id) || null;
  if (!ID_RE.test(taskId)) return fail(400, 'INVALID_INPUT', 'invalid task_id');
  if (goal.length < 1 || goal.length > 4000) return fail(400, 'INVALID_INPUT', 'goal must be 1..4000 chars');
  if (acceptance.length > 4000) return fail(400, 'INVALID_INPUT', 'acceptance must be <= 4000 chars');
  if (findTask(snap, taskId)) return fail(409, 'TASK_EXISTS', 'task_id already exists', { task: findTask(snap, taskId) });
  if (assignee && !activeMember(snap, assignee)) {
    return fail(400, 'ASSIGNEE_NOT_MEMBER', 'assignee_agent_id is not an active group member');
  }

  const rawSteps = Array.isArray(body.steps) ? body.steps : [];
  const steps: { step_id: string; assignee_agent_id: string; depends_on: string[] }[] = [];
  for (const raw of rawSteps) {
    const s = raw as Record<string, unknown>;
    const sid = str(s.step_id);
    const sa = str(s.assignee_agent_id);
    if (!ID_RE.test(sid)) return fail(400, 'INVALID_STEP', 'invalid step_id');
    if (!sa || !activeMember(snap, sa)) return fail(400, 'STEP_ASSIGNEE_NOT_MEMBER', `step ${sid} assignee must be an active member`);
    steps.push({ step_id: sid, assignee_agent_id: sa, depends_on: Array.isArray(s.depends_on) ? s.depends_on.map(String) : [] });
  }
  if (new Set(steps.map((s) => s.step_id)).size !== steps.length || !stepsAcyclic(steps)) {
    return fail(400, 'INVALID_STEP_GRAPH', 'steps must have unique step_id and an acyclic depends_on graph');
  }

  return {
    ok: true,
    commit: makeCommit(snap, body, {
      task_ops: [{ op: 'insert', task_id: taskId, goal, acceptance, assignee_agent_id: assignee, status: 'queued', epoch: 1 }],
      step_ops: steps.map((s) => ({
        op: 'insert' as const,
        task_id: taskId,
        step_id: s.step_id,
        epoch: 1,
        attempt: 1,
        assignee_agent_id: s.assignee_agent_id,
        depends_on: s.depends_on,
        status: 'pending' as const,
      })),
      event: newEvent(ctx, {
        task_id: taskId,
        sender_kind: 'user',
        sender_id: ctx.userId,
        kind: 'task.created',
        command_id: str(body.command_id) || null,
        body: { goal, acceptance, assignee_agent_id: assignee, steps },
      }),
    }),
  };
}

export function decideTaskClaim(snap: GroupSnapshot, body: Record<string, unknown>, ctx: DecideContext): Decision {
  const taskId = str(body.task_id);
  if (!ID_RE.test(taskId)) return fail(400, 'INVALID_INPUT', 'invalid task_id');
  const auth = verifyAgentCaller(snap, body, ctx);
  if (!auth.ok) return auth;
  const { agentId, deviceId } = auth;
  const task = findTask(snap, taskId);
  if (!task) return fail(404, 'TASK_NOT_FOUND', 'task not found', { task_id: taskId });

  const ttl = validLeaseTtl(body);
  const leaseUntil = ctx.now + ttl;
  const sameClaimant = task.claimed_by_device_id === deviceId && task.assignee_agent_id === agentId;

  if (task.status === 'completed' || task.status === 'cancelled' || task.status === 'failed' || task.status === 'awaiting_review') {
    return fail(409, 'TASK_NOT_CLAIMABLE', `task status ${task.status} cannot be claimed`, { task });
  }
  if (task.status === 'paused' || task.status === 'waiting_grant') {
    return fail(409, 'TASK_NOT_CLAIMABLE', `task status ${task.status} cannot be claimed`, { task });
  }
  if (task.status === 'running' && task.claimed_by_device_id && task.claimed_by_device_id !== deviceId) {
    const stepScoped = Boolean(str(body.step_id));
    const leaseActive = task.lease_expires_at === null || task.lease_expires_at >= ctx.now;
    if (!stepScoped && leaseActive) return fail(409, 'TASK_ALREADY_CLAIMED', 'task is currently leased by another device', { task });
  }

  const epochSteps = stepsAtEpoch(snap, task.task_id, task.epoch);
  const allEpochSteps = snap.steps.filter((s) => s.task_id === task.task_id && s.epoch === task.epoch);
  let target: StepRow | undefined;
  if (epochSteps.length > 0) {
    const stepId = str(body.step_id);
    const candidates = latestAttemptPerStep(epochSteps).filter(
      (s) => s.assignee_agent_id === agentId && (s.status === 'pending' || ((sameClaimant || s.claimed_by_device_id === deviceId) && (s.status === 'assigned' || s.status === 'running'))),
    );
    target = stepId ? candidates.find((s) => s.step_id === stepId) : candidates.find((s) => depsSatisfied(s, allEpochSteps));
    if (!target) {
      return fail(409, 'NO_CLAIMABLE_STEP', 'no pending step available for this agent and task', { task, epoch: task.epoch });
    }
    if (!depsSatisfied(target, allEpochSteps)) {
      return fail(409, 'DEPENDENCIES_NOT_MET', 'step dependencies are not satisfied yet', { task, step_id: target.step_id });
    }
  }

  const stepOps: StepOp[] = target
    ? [
        {
          op: 'update',
          task_id: task.task_id,
          step_id: target.step_id,
          epoch: task.epoch,
          attempt: target.attempt,
          expected_status: target.status,
          patch: { status: 'running', claimed_by_device_id: deviceId, lease_expires_at: leaseUntil },
        },
      ]
    : [];

  const activeStepLeases = allEpochSteps
    .filter((s) => s.status === 'running' || s === target)
    .map((s) => (s === target ? leaseUntil : (s.lease_expires_at ?? 0)));

  return {
    ok: true,
    commit: makeCommit(snap, body, {
      task_ops: [
        {
          op: 'update',
          task_id: task.task_id,
          expected_revision: task.revision,
          patch: {
            status: 'running',
            assignee_agent_id: task.assignee_agent_id ?? agentId,
            claimed_by_device_id: task.claimed_by_device_id && task.status === 'running' && !str(body.step_id) ? task.claimed_by_device_id : target ? (task.claimed_by_device_id ?? deviceId) : deviceId,
            lease_expires_at: Math.max(leaseUntil, ...activeStepLeases),
            membership_version: snap.group!.membership_version,
          },
        },
      ],
      step_ops: stepOps,
      event: newEvent(ctx, {
        task_id: task.task_id,
        sender_kind: 'system',
        sender_id: 'coordinator',
        kind: target ? 'step.assign' : 'task.claimed',
        command_id: str(body.command_id) || null,
        body: {
          task_id: task.task_id,
          goal: task.goal,
          acceptance: task.acceptance,
          ...(target
            ? { step_id: target.step_id, step_attempt: target.attempt, depends_on: target.depends_on }
            : {}),
          agent_id: agentId,
          host_device_id: deviceId,
          epoch: task.epoch,
          lease_expires_at: leaseUntil,
          membership_version: snap.group!.membership_version,
        },
      }),
    }),
  };
}

export function decideTaskHeartbeat(snap: GroupSnapshot, body: Record<string, unknown>, ctx: DecideContext): Decision {
  const task = findTask(snap, str(body.task_id));
  if (!task) return fail(404, 'TASK_NOT_FOUND', 'task not found');
  const deviceId = str(body.device_id);
  if (!deviceId || !ctx.device || ctx.device.revoked_at !== null || ctx.device.id !== deviceId) {
    return fail(403, 'INVALID_DEVICE', 'active device_id is required');
  }
  const epoch = Number(body.epoch);
  if (!Number.isSafeInteger(epoch)) return fail(400, 'INVALID_INPUT', 'epoch is required');
  if (task.epoch !== epoch) {
    return fail(409, 'STALE_EPOCH', 'task epoch changed', { task });
  }
  const leaseUntil = ctx.now + validLeaseTtl(body);
  const callerAgentId = str(body.agent_id);
  const boundMember = (agentId: string) => {
    const m = activeMember(snap, agentId);
    return m !== undefined && m.host_device_id === deviceId;
  };

  const stepId = str(body.step_id);
  if (stepId) {
    const step = latestAttemptPerStep(
      snap.steps.filter((s) => s.task_id === task.task_id && s.epoch === task.epoch && s.step_id === stepId),
    )[0];
    if (!step) return fail(404, 'STEP_NOT_FOUND', 'step not found for current epoch');
    const memberOk = callerAgentId ? boundMember(callerAgentId) : boundMember(step.assignee_agent_id);
    if (!memberOk) {
      return fail(403, 'AGENT_NOT_BOUND_MEMBER', 'device has no active group membership for this step');
    }
    if (task.status !== 'running') {
      return fail(409, 'LEASE_LOST', `task status ${task.status} cannot extend step lease`, { task });
    }
    if (step.status !== 'running' || step.claimed_by_device_id !== deviceId) {
      return fail(409, 'LEASE_LOST', 'step is no longer running on this device', { step });
    }
    if (step.lease_expires_at !== null && step.lease_expires_at < ctx.now) {
      return fail(409, 'LEASE_LOST', 'step lease has expired', { step });
    }
    return {
      ok: true,
      commit: {
        user_id: ctx.userId,
        group_id: snap.group!.group_id,
        step_ops: [
          { op: 'update', task_id: task.task_id, step_id: step.step_id, epoch: step.epoch, attempt: step.attempt, expected_status: 'running', patch: { lease_expires_at: leaseUntil } },
        ],
        event: null,
      },
      response: { lease_expires_at: leaseUntil },
    };
  }

  const deviceMemberOk = callerAgentId
    ? boundMember(callerAgentId)
    : snap.members.some((m) => m.host_device_id === deviceId && m.left_at === null);
  if (!deviceMemberOk) {
    return fail(403, 'AGENT_NOT_BOUND_MEMBER', 'device is not bound to an active group member');
  }

  const heldRunningSteps = stepsAtEpoch(snap, task.task_id, task.epoch)
    .filter((s) => s.status === 'running' && s.claimed_by_device_id === deviceId
      && (s.lease_expires_at === null || s.lease_expires_at >= ctx.now))
    .map((s) => ({
      op: 'update' as const,
      task_id: task.task_id,
      step_id: s.step_id,
      epoch: s.epoch,
      attempt: s.attempt,
      expected_status: 'running' as const,
      patch: { lease_expires_at: leaseUntil },
    }));

  return {
    ok: true,
    commit: {
      user_id: ctx.userId,
      group_id: snap.group!.group_id,
      task_ops: [
        { op: 'lease', task_id: task.task_id, expected_epoch: epoch, expected_device_id: deviceId, lease_expires_at: leaseUntil },
      ],
      ...(heldRunningSteps.length ? { step_ops: heldRunningSteps } : {}),
      event: null,
    },
    response: { lease_expires_at: leaseUntil },
  };
}
