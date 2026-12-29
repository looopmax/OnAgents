import type { Decision, GroupSnapshot, StepOp } from './types.ts';
import {
  TERMINAL_TASK_STATUSES,
  fail,
  findTask,
  latestAttemptPerStep,
  makeCommit,
  newEvent,
  stepsAtEpoch,
  str,
  type DecideContext,
} from './decide_common.ts';
import { resetForNewEpoch } from './decide_result.ts';

export function decideTaskReview(snap: GroupSnapshot, body: Record<string, unknown>, ctx: DecideContext): Decision {
  const task = findTask(snap, str(body.task_id));
  if (!task) return fail(404, 'TASK_NOT_FOUND', 'task not found');
  const decision = str(body.decision);
  if (decision !== 'accept' && decision !== 'request_changes') {
    return fail(400, 'INVALID_INPUT', 'decision must be accept or request_changes');
  }
  if (body.expected_revision !== undefined && Number(body.expected_revision) !== task.revision) {
    return fail(409, 'TASK_REVISION_CONFLICT', 'task revision does not match', { task });
  }
  const taskArtifacts = snap.artifacts.filter((a) => a.task_id === task.task_id);
  const latest = taskArtifacts.reduce<number>((acc, a) => Math.max(acc, a.version), 0);
  const latestArtifact = taskArtifacts.find((a) => a.version === latest) ?? null;
  if (body.artifact_version !== undefined && Number(body.artifact_version) !== latest) {
    return fail(409, 'ARTIFACT_VERSION_CONFLICT', 'artifact version is not the latest', { task, artifact: latestArtifact });
  }
  if (task.status !== 'awaiting_review' && decision === 'accept') {
    return fail(409, 'TASK_NOT_AWAITING_REVIEW', `task status ${task.status} is not awaiting_review`, { task });
  }
  if (TERMINAL_TASK_STATUSES.includes(task.status)) {
    return fail(409, 'TASK_ALREADY_TERMINAL', `task is already ${task.status}`, { task });
  }

  const comment = str(body.comment);
  if (decision === 'accept') {
    return {
      ok: true,
      commit: makeCommit(snap, body, {
        task_ops: [
          { op: 'update', task_id: task.task_id, expected_revision: task.revision, patch: { status: 'completed', lease_expires_at: null } },
        ],
        artifact_op: latestArtifact ? { op: 'set_status', artifact_id: latestArtifact.artifact_id, version: latestArtifact.version, status: 'accepted' } : null,
        event: newEvent(ctx, {
          task_id: task.task_id,
          sender_kind: 'user',
          sender_id: ctx.userId,
          kind: 'task.accepted',
          command_id: str(body.command_id) || null,
          body: { task_id: task.task_id, artifact_version: latest || null, comment },
        }),
      }),
    };
  }

  const { taskPatch, stepOps } = resetForNewEpoch(task, snap);
  return {
    ok: true,
    commit: makeCommit(snap, body, {
      task_ops: [
        { op: 'update', task_id: task.task_id, expected_revision: task.revision, patch: { ...taskPatch, status: 'queued' } },
      ],
      step_ops: stepOps,
      artifact_op: latestArtifact
        ? { op: 'set_status', artifact_id: latestArtifact.artifact_id, version: latestArtifact.version, status: 'changes_requested' }
        : null,
      event: newEvent(ctx, {
        task_id: task.task_id,
        sender_kind: 'user',
        sender_id: ctx.userId,
        kind: 'task.changes_requested',
        command_id: str(body.command_id) || null,
        body: { task_id: task.task_id, from_epoch: task.epoch, to_epoch: task.epoch + 1, comment },
      }),
    }),
  };
}

export function decideTaskCancel(snap: GroupSnapshot, body: Record<string, unknown>, ctx: DecideContext): Decision {
  const task = findTask(snap, str(body.task_id));
  if (!task) return fail(404, 'TASK_NOT_FOUND', 'task not found');
  if (TERMINAL_TASK_STATUSES.includes(task.status)) {
    return fail(409, 'TASK_ALREADY_TERMINAL', `task is already ${task.status}`, { task });
  }
  const newEpoch = task.epoch + 1;
  const stepOps: StepOp[] = latestAttemptPerStep(stepsAtEpoch(snap, task.task_id, task.epoch))
    .filter((s) => s.status === 'pending' || s.status === 'assigned' || s.status === 'running')
    .map((s) => ({
      op: 'update',
      task_id: task.task_id,
      step_id: s.step_id,
      epoch: s.epoch,
      attempt: s.attempt,
      expected_status: s.status,
      patch: { status: 'cancelled', lease_expires_at: null },
    }));

  return {
    ok: true,
    commit: makeCommit(snap, body, {
      task_ops: [
        {
          op: 'update',
          task_id: task.task_id,
          expected_revision: task.revision,
          patch: { status: 'cancelled', epoch: newEpoch, claimed_by_device_id: null, lease_expires_at: null },
        },
      ],
      step_ops: stepOps,
      event: newEvent(ctx, {
        task_id: task.task_id,
        sender_kind: 'user',
        sender_id: ctx.userId,
        kind: 'task.cancelled',
        command_id: str(body.command_id) || null,
        body: { task_id: task.task_id, from_epoch: task.epoch, to_epoch: newEpoch, reason: str(body.reason) },
      }),
    }),
  };
}

export function decideTaskPauseOrResume(snap: GroupSnapshot, body: Record<string, unknown>, ctx: DecideContext, isResume: boolean): Decision {
  const task = findTask(snap, str(body.task_id));
  if (!task) return fail(404, 'TASK_NOT_FOUND', 'task not found');
  if (TERMINAL_TASK_STATUSES.includes(task.status)) return fail(409, 'TASK_ALREADY_TERMINAL', `task is already ${task.status}`, { task });
  if (isResume && task.status !== 'paused') return fail(409, 'INVALID_TASK_STATE', 'only paused tasks can be resumed', { task });
  if (!isResume && task.status === 'paused') return fail(409, 'INVALID_TASK_STATE', 'task is already paused', { task });

  if (isResume) {
    const { taskPatch, stepOps } = resetForNewEpoch(task, snap);
    return {
      ok: true,
      commit: makeCommit(snap, body, {
        task_ops: [{ op: 'update', task_id: task.task_id, expected_revision: task.revision, patch: { ...taskPatch, status: 'queued', membership_version: snap.group!.membership_version } }],
        step_ops: stepOps,
        event: newEvent(ctx, {
          task_id: task.task_id,
          sender_kind: 'user',
          sender_id: ctx.userId,
          kind: 'task.resumed',
          command_id: str(body.command_id) || null,
          body: { task_id: task.task_id, epoch: task.epoch + 1 },
        }),
      }),
    };
  }

  const stepOps: StepOp[] = latestAttemptPerStep(stepsAtEpoch(snap, task.task_id, task.epoch))
    .filter((s) => s.status === 'assigned' || s.status === 'running')
    .map((s) => ({
      op: 'update',
      task_id: task.task_id,
      step_id: s.step_id,
      epoch: s.epoch,
      attempt: s.attempt,
      expected_status: s.status,
      patch: { status: 'pending', claimed_by_device_id: null, lease_expires_at: null },
    }));

  return {
    ok: true,
    commit: makeCommit(snap, body, {
      task_ops: [
        { op: 'update', task_id: task.task_id, expected_revision: task.revision, patch: { status: 'paused', claimed_by_device_id: null, lease_expires_at: null } },
      ],
      ...(stepOps.length ? { step_ops: stepOps } : {}),
      event: newEvent(ctx, {
        task_id: task.task_id,
        sender_kind: 'user',
        sender_id: ctx.userId,
        kind: 'task.paused',
        command_id: str(body.command_id) || null,
        body: { task_id: task.task_id, reason: str(body.reason) },
      }),
    }),
  };
}
