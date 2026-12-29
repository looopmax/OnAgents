import type { CommitRequest, Decision, GroupSnapshot, StepOp, TaskRow, TaskStatus } from './types.ts';
import {
  ID_RE,
  HASH_RE,
  fail,
  findTask,
  latestAttemptPerStep,
  makeCommit,
  newEvent,
  stepsAtEpoch,
  str,
  verifyAgentCaller,
  type DecideContext,
} from './decide_common.ts';

export function decideStepSubmit(snap: GroupSnapshot, body: Record<string, unknown>, ctx: DecideContext): Decision {
  const task = findTask(snap, str(body.task_id));
  if (!task) return fail(404, 'TASK_NOT_FOUND', 'task not found');
  const auth = verifyAgentCaller(snap, body, ctx);
  if (!auth.ok) return auth;
  const { agentId, deviceId } = auth;
  const epoch = Number(body.epoch);
  if (!Number.isSafeInteger(epoch)) return fail(400, 'INVALID_INPUT', 'epoch is required');
  const stepId = str(body.step_id);
  if (!ID_RE.test(stepId)) return fail(400, 'INVALID_INPUT', 'invalid step_id');
  const attempt = Number(body.attempt ?? 1);
  const result = body.result && typeof body.result === 'object' && !Array.isArray(body.result)
    ? (body.result as Record<string, unknown>)
    : { value: body.result ?? null };
  if (JSON.stringify(result).length > 32768) return fail(400, 'RESULT_TOO_LARGE', 'step result exceeds 32KB');
  const outcome = str(body.status, 'submitted');
  if (outcome !== 'submitted' && outcome !== 'failed') return fail(400, 'INVALID_INPUT', 'status must be submitted or failed');

  if (epoch !== task.epoch || task.status !== 'running') {
    const auditOnly = newEvent(ctx, {
      task_id: task.task_id,
      sender_kind: 'system',
      sender_id: 'coordinator',
      kind: 'audit.stale_result_dropped',
      command_id: str(body.command_id) || null,
      body: { task_id: task.task_id, step_id: stepId, epoch, current_epoch: task.epoch, reason: epoch !== task.epoch ? 'stale_epoch' : 'task_not_running' },
    });
    return {
      ok: true,
      commit: { user_id: ctx.userId, group_id: snap.group!.group_id, event: auditOnly },
      response: { accepted: false, stale: true, current_epoch: task.epoch, task },
    };
  }

  const step = snap.steps.find(
    (s) => s.task_id === task.task_id && s.epoch === epoch && s.step_id === stepId && s.attempt === attempt,
  );
  if (!step) return fail(404, 'STEP_NOT_FOUND', 'step not found for this epoch');
  if (step.assignee_agent_id !== agentId) return fail(403, 'STEP_ASSIGNEE_MISMATCH', 'step belongs to another agent');
  const holder = step.claimed_by_device_id ?? task.claimed_by_device_id;
  if (holder && holder !== deviceId) {
    return fail(403, 'STEP_DEVICE_MISMATCH', 'step is claimed by another device', { step });
  }
  if (step.status !== 'running' && step.status !== 'assigned') {
    return fail(409, 'STEP_NOT_ACTIVE', `step status ${step.status} cannot be submitted again`, { step });
  }
  const stepExpired = step.lease_expires_at !== null && step.lease_expires_at !== undefined && step.lease_expires_at < ctx.now;
  const taskExpired = task.lease_expires_at !== null && task.lease_expires_at !== undefined && task.lease_expires_at < ctx.now;
  if (stepExpired || taskExpired) {
    return fail(409, 'LEASE_EXPIRED', 'step or task lease has expired', { step, task });
  }

  let artifactOp: CommitRequest['artifact_op'] = null;
  if (body.artifact && typeof body.artifact === 'object' && !Array.isArray(body.artifact)) {
    const a = body.artifact as Record<string, unknown>;
    const aid = str(a.artifact_id, stepId);
    if (!ID_RE.test(aid)) return fail(400, 'INVALID_INPUT', 'invalid artifact_id');
    const hash = str(a.content_hash);
    if (hash && !HASH_RE.test(hash)) return fail(400, 'INVALID_INPUT', 'content_hash must be 64 hex chars or empty');
    artifactOp = {
      op: 'insert_version',
      task_id: task.task_id,
      artifact_id: aid,
      title: str(a.title, aid),
      content_hash: hash,
      uri: str(a.uri),
      citations: Array.isArray(a.citations) ? a.citations : [],
      open_issues: Array.isArray(a.open_issues) ? a.open_issues : [],
      status: 'submitted',
    };
  }

  const siblings = stepsAtEpoch(snap, task.task_id, epoch).filter((s) => s.step_id !== stepId || s.attempt !== attempt);
  const othersDone = siblings.every((s) => s.status === 'submitted' || s.status === 'completed');
  const nextStatus: TaskStatus = outcome === 'failed' ? 'failed' : othersDone ? 'awaiting_review' : 'running';
  const remainingLeases = siblings
    .filter((s) => s.status === 'running' || s.status === 'assigned')
    .map((s) => s.lease_expires_at ?? 0);
  const nextLease = nextStatus === 'running' ? Math.max(0, ...remainingLeases) || task.lease_expires_at : null;

  return {
    ok: true,
    commit: makeCommit(snap, body, {
      task_ops: [
        {
          op: 'update',
          task_id: task.task_id,
          expected_revision: task.revision,
          patch: {
            status: nextStatus,
            lease_expires_at: nextLease,
          },
        },
      ],
      step_ops: [
        {
          op: 'update',
          task_id: task.task_id,
          step_id: stepId,
          epoch,
          attempt,
          expected_status: step.status,
          patch: { status: outcome, result, lease_expires_at: null },
        },
      ],
      artifact_op: artifactOp,
      event: newEvent(ctx, {
        task_id: task.task_id,
        sender_kind: 'agent',
        sender_id: agentId,
        sender_device_id: deviceId,
        kind: 'step.result',
        reply_to: str(body.reply_to) || null,
        command_id: str(body.command_id) || null,
        body: { task_id: task.task_id, step_id: stepId, attempt, epoch, status: outcome, result, task_status: nextStatus },
      }),
    }),
  };
}

export function resetForNewEpoch(task: TaskRow, snap: GroupSnapshot): { taskPatch: Record<string, unknown>; stepOps: StepOp[] } {
  const newEpoch = task.epoch + 1;
  const currentSteps = latestAttemptPerStep(stepsAtEpoch(snap, task.task_id, task.epoch));
  const stepOps: StepOp[] = [];
  for (const s of currentSteps) {
    if (s.status === 'pending' || s.status === 'assigned' || s.status === 'running') {
      stepOps.push({
        op: 'update',
        task_id: task.task_id,
        step_id: s.step_id,
        epoch: s.epoch,
        attempt: s.attempt,
        expected_status: s.status,
        patch: { status: 'cancelled', lease_expires_at: null },
      });
    }
    stepOps.push({
      op: 'insert',
      task_id: task.task_id,
      step_id: s.step_id,
      epoch: newEpoch,
      attempt: 1,
      assignee_agent_id: s.assignee_agent_id,
      depends_on: s.depends_on,
      status: 'pending',
    });
  }
  return {
    taskPatch: { epoch: newEpoch, claimed_by_device_id: null, lease_expires_at: null },
    stepOps,
  };
}
