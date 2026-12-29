import type {
  CommitRequest,
  Decision,
  DeviceRow,
  EventRow,
  EventSpec,
  GroupSnapshot,
  MemberRow,
  StepRow,
  TaskRow,
  TaskStatus,
} from './types.ts';

export const TERMINAL_TASK_STATUSES: TaskStatus[] = ['completed', 'cancelled', 'failed'];
export const ID_RE = /^[A-Za-z0-9_-]{1,64}$/;
export const KIND_RE = /^[a-z][a-z0-9_.]{0,39}$/;
export const HASH_RE = /^[0-9a-f]{64}$/;
export const RESERVED_KIND_PREFIXES = ['task.', 'step.', 'artifact.', 'member.', 'group.', 'audit.'];

export interface DecideContext {
  userId: string;
  now: number;
  eventId: string;
  device: DeviceRow | null;
  agentRegistered: boolean;
  replyEvent: EventRow | null;
}

type DecisionFailure = Extract<Decision, { ok: false }>;

export function fail(status: number, code: string, message: string, details?: Record<string, unknown>): DecisionFailure {
  return { ok: false, status, code, message, ...(details ? { details } : {}) };
}

export function str(value: unknown, fallback = ''): string {
  return typeof value === 'string' ? value : fallback;
}

export function validLeaseTtl(body: Record<string, unknown>): number {
  const raw = Number(body.lease_seconds ?? 120);
  if (!Number.isFinite(raw)) return 120;
  return Math.max(15, Math.min(Math.floor(raw), 600));
}

export function activeMember(snap: GroupSnapshot, agentId: string): MemberRow | undefined {
  return snap.members.find((m) => m.agent_id === agentId && m.left_at === null);
}

export function findTask(snap: GroupSnapshot, taskId: string): TaskRow | undefined {
  return snap.tasks.find((t) => t.task_id === taskId);
}

export function stepsAtEpoch(snap: GroupSnapshot, taskId: string, epoch: number): StepRow[] {
  return snap.steps.filter((s) => s.task_id === taskId && s.epoch === epoch);
}

export function latestAttemptPerStep(steps: StepRow[]): StepRow[] {
  const byStep = new Map<string, StepRow>();
  for (const s of steps) {
    const prev = byStep.get(s.step_id);
    if (!prev || s.attempt > prev.attempt) byStep.set(s.step_id, s);
  }
  return [...byStep.values()];
}

export function newEvent(ctx: DecideContext, fields: Omit<EventSpec, 'event_id'>): EventSpec {
  return { event_id: ctx.eventId, ...fields };
}

export function makeCommit(snap: GroupSnapshot, body: Record<string, unknown>, parts: Partial<CommitRequest>): CommitRequest {
  return {
    user_id: snap.group!.user_id,
    group_id: snap.group!.group_id,
    event: null,
    ...parts,
    ...(body.expected_membership_version !== undefined
      ? { expected_membership_version: Number(body.expected_membership_version) }
      : {}),
  };
}

export function verifyAgentCaller(snap: GroupSnapshot, body: Record<string, unknown>, ctx: DecideContext):
  | { ok: true; agentId: string; deviceId: string }
  | Decision {
  const deviceId = str(body.device_id);
  const agentId = str(body.agent_id);
  if (!deviceId || !agentId) return fail(400, 'INVALID_INPUT', 'device_id and agent_id are required');
  if (!ctx.device || ctx.device.revoked_at !== null || ctx.device.id !== deviceId) {
    return fail(403, 'INVALID_DEVICE', 'device is not an active device of this account');
  }
  if (!ctx.agentRegistered) {
    return fail(403, 'AGENT_NOT_ON_DEVICE', 'agent_key is not registered on this device');
  }
  const member = activeMember(snap, agentId);
  if (!member || member.host_device_id !== deviceId) {
    return fail(403, 'AGENT_NOT_BOUND_MEMBER', 'agent is not an active member bound to this device', {
      group_id: snap.group!.group_id,
    });
  }
  return { ok: true, agentId, deviceId };
}

export function depsSatisfied(step: StepRow, allEpochSteps: StepRow[]): boolean {
  return step.depends_on.every((dep) =>
    allEpochSteps.some((s) => s.step_id === dep && (s.status === 'submitted' || s.status === 'completed')),
  );
}

export function stepsAcyclic(steps: { step_id: string; depends_on: string[] }[]): boolean {
  const ids = new Set(steps.map((s) => s.step_id));
  const indeg = new Map<string, number>();
  const children = new Map<string, string[]>();
  for (const s of steps) {
    if (!indeg.has(s.step_id)) indeg.set(s.step_id, 0);
    for (const d of s.depends_on) {
      if (!ids.has(d)) return false;
      children.set(d, [...(children.get(d) ?? []), s.step_id]);
      indeg.set(s.step_id, (indeg.get(s.step_id) ?? 0) + 1);
    }
  }
  const queue = [...indeg.entries()].filter(([, n]) => n === 0).map(([id]) => id);
  let visited = 0;
  while (queue.length) {
    const cur = queue.shift()!;
    visited += 1;
    for (const next of children.get(cur) ?? []) {
      const n = (indeg.get(next) ?? 0) - 1;
      indeg.set(next, n);
      if (n === 0) queue.push(next);
    }
  }
  return visited === steps.length;
}
