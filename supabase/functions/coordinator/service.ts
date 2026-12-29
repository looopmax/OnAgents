import type { CommitResponse, EventRow, GroupSnapshot } from './types.ts';
import { decideAction } from './decide.ts';
import { StoreHttpError, type GroupStore } from './store.ts';

export interface ServiceOptions {
  store: GroupStore;
  now?: () => number;
  eventId?: () => string;
  maxRetries?: number;
}

export interface ServiceResult {
  status: number;
  body: Record<string, unknown>;
}

const RETRYABLE_CODES = new Set(['TASK_REVISION_CONFLICT', 'REVISION_CONFLICT', 'STEP_CONFLICT']);
const GROUP_ID_RE = /^[A-Za-z0-9_-]{1,64}$/;
const SPACE_ID_RE = /^[0-9a-f]{32}$/;

function str(value: unknown, fallback = ''): string {
  return typeof value === 'string' ? value : fallback;
}

function commitStatus(code: string | undefined): number {
  if (!code) return 500;
  if (code.endsWith('_NOT_FOUND')) return 404;
  if (code.startsWith('INVALID_') || code === 'SENDER_MISMATCH') return 400;
  return 409;
}

export class CoordinatorService {
  private store: GroupStore;
  private now: () => number;
  private eventId: () => string;
  private maxRetries: number;

  constructor(options: ServiceOptions) {
    this.store = options.store;
    this.now = options.now ?? (() => Math.floor(Date.now() / 1000));
    this.eventId = options.eventId ?? (() => `ev-${crypto.randomUUID().replace(/-/g, '')}`);
    this.maxRetries = options.maxRetries ?? 8;
  }

  async handle(userId: string, body: Record<string, unknown>, isService = false): Promise<ServiceResult> {
    const action = str(body.action);
    if (!action) return this.error(400, 'INVALID_INPUT', 'action is required');

    try {
      if (action === 'sweep') {
        if (!isService) return this.error(403, 'FORBIDDEN', 'sweep requires service role token');
        const result = await this.store.sweepExpired(Number(body.limit ?? 100));
        return { status: 200, body: result as Record<string, unknown> };
      }
      if (action === 'group.list') {
        const groups = await this.store.listGroups(userId);
        return { status: 200, body: { ok: true, groups } };
      }
      if (action === 'group.sync') {
        return await this.sync(userId, body);
      }
      if (action === 'group.create') {
        return await this.createGroup(userId, body);
      }
      const groupId = str(body.group_id);
      if (!groupId || !GROUP_ID_RE.test(groupId)) return this.error(400, 'INVALID_INPUT', 'valid group_id is required');
      return await this.runCommitAction(userId, groupId, action, body, false);
    } catch (err) {
      if (err instanceof StoreHttpError) {
        return this.error(err.status >= 400 && err.status < 500 ? err.status : 502, err.code ?? 'STORE_ERROR', err.message);
      }
      return this.error(500, 'INTERNAL_ERROR', err instanceof Error ? err.message : 'unknown error');
    }
  }

  private error(status: number, code: string, message: string, extra?: Record<string, unknown>): ServiceResult {
    return { status, body: { ok: false, code, message, ...extra } };
  }

  private async sync(userId: string, body: Record<string, unknown>): Promise<ServiceResult> {
    const groupId = str(body.group_id);
    if (!groupId) return this.error(400, 'INVALID_INPUT', 'group_id is required');
    const group = await this.store.getGroup(userId, groupId);
    if (!group) return this.error(404, 'GROUP_NOT_FOUND', 'group not found');
    const sinceSeq = Math.max(0, Number(body.since_seq ?? 0) || 0);
    const limit = Math.max(1, Math.min(Number(body.limit ?? 200) || 200, 1000));
    const [members, tasks, steps, artifacts, events] = await Promise.all([
      this.store.listActiveMembers(userId, groupId),
      this.store.listTasks(userId, groupId),
      this.store.listSteps(userId, groupId),
      this.store.listArtifacts(userId, groupId),
      this.store.listEvents(userId, groupId, sinceSeq, limit),
    ]);
    const lastEventSeq = events.length ? events[events.length - 1].seq : sinceSeq;
    return {
      status: 200,
      body: {
        ok: true,
        group,
        members,
        tasks,
        steps,
        artifacts,
        events,
        cursor: {
          since_seq: sinceSeq,
          next_seq: lastEventSeq,
          last_seq: group.last_seq,
          membership_version: group.membership_version,
          group_revision: group.revision,
          has_more: lastEventSeq < group.last_seq,
        },
      },
    };
  }

  private async createGroup(userId: string, body: Record<string, unknown>): Promise<ServiceResult> {
    const groupId = str(body.group_id);
    const name = str(body.name);
    if (!GROUP_ID_RE.test(groupId)) return this.error(400, 'INVALID_INPUT', 'group_id must be [A-Za-z0-9_-]{1,64}');
    if (name.length < 1 || name.length > 80) return this.error(400, 'INVALID_INPUT', 'name must be 1..80 chars');
    const spaceId = body.space_id === undefined ? crypto.randomUUID().replace(/-/g, '') : str(body.space_id);
    if (!SPACE_ID_RE.test(spaceId)) return this.error(400, 'INVALID_INPUT', 'space_id must be 32 hex chars');
    const commandId = str(body.command_id) || null;

    const existing = await this.store.getGroup(userId, groupId);
    if (existing) {
      if (commandId) {
        const prior = await this.store.getEventByCommand(userId, groupId, commandId);
        if (prior && prior.kind === 'group.created') {
          return { status: 200, body: { ok: true, deduplicated: true, group: existing, event: prior, seq: prior.seq } };
        }
      }
      return this.error(409, 'GROUP_EXISTS', 'group_id already exists', { group: existing });
    }

    let group: GroupRow;
    try {
      group = await this.store.createGroup(userId, { space_id: spaceId, group_id: groupId, name });
    } catch (err) {
      if (err instanceof StoreHttpError && err.status === 409) {
        const raced = await this.store.getGroup(userId, groupId);
        if (raced && commandId) {
          const prior = await this.store.getEventByCommand(userId, groupId, commandId);
          if (prior) return { status: 200, body: { ok: true, deduplicated: true, group: raced, event: prior, seq: prior.seq } };
        }
      }
      throw err;
    }

    const initialMembers = Array.isArray(body.members) ? body.members : [];
    const memberOps = initialMembers.map((raw) => {
      const m = raw as Record<string, unknown>;
      return { op: 'upsert' as const, agent_id: str(m.agent_id), host_device_id: str(m.host_device_id), duty: str(m.duty, 'member') };
    });

    const now = this.now();
    const commit = await this.store.commit({
      user_id: userId,
      group_id: group.group_id,
      bump_membership: memberOps.length > 0,
      ...(body.lead_agent_id !== undefined ? { lead_agent_id: str(body.lead_agent_id) || null } : {}),
      ...(memberOps.length ? { member_ops: memberOps } : {}),
      event: {
        event_id: this.eventId(),
        task_id: null,
        sender_kind: 'user',
        sender_id: userId,
        kind: 'group.created',
        command_id: commandId,
        body: { name, space_id: spaceId },
      },
    });
    if (!commit.ok) return this.commitError(commit);
    const fresh = (await this.store.getGroup(userId, groupId)) ?? group;
    return {
      status: 201,
      body: {
        ok: true,
        group: fresh,
        members: memberOps.length ? await this.store.listActiveMembers(userId, groupId) : [],
        event: commit.event,
        seq: commit.seq,
        created_at: now,
      },
    };
  }

  private commitError(commit: CommitResponse): ServiceResult {
    const extra: Record<string, unknown> = {};
    for (const key of ['task', 'step', 'event', 'current_revision', 'membership_version'] as const) {
      const value = (commit as unknown as Record<string, unknown>)[key];
      if (value !== undefined && value !== null) extra[key] = value;
    }
    return this.error(commitStatus(commit.code), commit.code ?? 'COMMIT_FAILED', commit.message ?? commit.code ?? 'commit failed', extra);
  }

  private async runCommitAction(
    userId: string,
    groupId: string,
    action: string,
    body: Record<string, unknown>,
    _isCreate: boolean,
  ): Promise<ServiceResult> {
    const commandId = str(body.command_id);
    if (commandId) {
      const prior = await this.store.getEventByCommand(userId, groupId, commandId);
      if (prior) {
        if (this.matchesPrior(action, body, prior)) {
          const task = prior.task_id ? (await this.store.listTasks(userId, groupId)).find((t) => t.task_id === prior.task_id) : undefined;
          return {
            status: 200,
            body: { ok: true, deduplicated: true, seq: prior.seq, event: prior, ...(task ? { task } : {}) },
          };
        }
        return this.error(409, 'COMMAND_CONFLICT', 'command_id already used with different content', { event: prior });
      }
    }

    for (let attempt = 0; attempt < this.maxRetries; attempt++) {
      const group = await this.store.getGroup(userId, groupId);
      if (!group) return this.error(404, 'GROUP_NOT_FOUND', 'group not found');

      const [members, tasks, steps, artifacts] = await Promise.all([
        this.store.listActiveMembers(userId, groupId),
        this.store.listTasks(userId, groupId),
        this.store.listSteps(userId, groupId),
        this.store.listArtifacts(userId, groupId),
      ]);
      const snap: GroupSnapshot = { group, members, tasks, steps, artifacts };

      const deviceId = str(body.device_id);
      const agentId = str(body.agent_id);
      const replyTo = str(body.reply_to);
      const [device, agentRow, replyEvent] = await Promise.all([
        deviceId ? this.store.getDevice(userId, deviceId) : Promise.resolve(null),
        deviceId && agentId ? this.store.getAgentOnDevice(userId, deviceId, agentId) : Promise.resolve(null),
        replyTo ? this.store.getEventById(userId, groupId, replyTo) : Promise.resolve(null),
      ]);

      const decision = decideAction(action, snap, body, {
        userId,
        now: this.now(),
        eventId: this.eventId(),
        device,
        agentRegistered: agentRow !== null,
        replyEvent,
      });
      if (!decision.ok) {
        return this.error(decision.status, decision.code, decision.message, decision.details);
      }

      if (decision.commit) {
        const committed = await this.store.commit(decision.commit);
        if (committed.ok) {
          return this.commitSuccess(committed, decision.response);
        }
        if (committed.code && RETRYABLE_CODES.has(committed.code)) {
          if (commandId) {
            const prior = await this.store.getEventByCommand(userId, groupId, commandId);
            if (prior && this.matchesPrior(action, body, prior)) {
              return { status: 200, body: { ok: true, deduplicated: true, seq: prior.seq, event: prior } };
            }
          }
          continue;
        }
        return this.commitError(committed);
      }

      return { status: 200, body: { ok: true, ...decision.response } };
    }

    return this.error(409, 'CONTENTION_RETRY_EXHAUSTED', 'group state kept changing; retry with the same command_id');
  }

  private commitSuccess(committed: CommitResponse, extra?: Record<string, unknown>): ServiceResult {
    const response: Record<string, unknown> = {
      ok: true,
      deduplicated: committed.deduplicated ?? false,
      seq: committed.seq,
      membership_version: committed.membership_version,
      group_revision: committed.group_revision,
      event: committed.event ?? null,
      ...(extra ?? {}),
    };
    if (committed.task) response.task = committed.task;
    if (committed.tasks?.length) response.tasks = committed.tasks;
    if (committed.steps?.length) response.steps = committed.steps;
    if (committed.artifact) response.artifact = committed.artifact;
    return { status: 200, body: response };
  }

  private matchesPrior(action: string, body: Record<string, unknown>, prior: EventRow): boolean {
    const b = prior.body as Record<string, unknown>;
    const taskOk = !body.task_id || prior.task_id === String(body.task_id);
    if (!taskOk) return false;
    switch (action) {
      case 'message.send': {
        const expectedSender = body.sender_kind === 'agent' ? 'agent' : 'user';
        const expectedKind = str(body.kind, expectedSender === 'agent' ? 'agent.message' : 'user.message');
        const expectedBody = body.body && typeof body.body === 'object' && !Array.isArray(body.body)
          ? body.body
          : { text: str(body.text) };
        return prior.kind === expectedKind
          && prior.sender_kind === expectedSender
          && JSON.stringify(prior.body) === JSON.stringify(expectedBody);
      }
      case 'task.create':
        return prior.kind === 'task.created' && b.goal === body.goal && b.acceptance === str(body.acceptance);
      case 'task.claim':
        return (prior.kind === 'step.assign' || prior.kind === 'task.claimed')
          && b.host_device_id === str(body.device_id)
          && b.agent_id === str(body.agent_id)
          && (!body.step_id || b.step_id === str(body.step_id));
      case 'step.submit':
        return prior.kind === 'step.result'
          && b.step_id === str(body.step_id)
          && b.epoch === Number(body.epoch)
          && JSON.stringify(b.result ?? {}) === JSON.stringify(body.result && typeof body.result === 'object' ? body.result : { value: body.result ?? null });
      case 'task.cancel':
        return prior.kind === 'task.cancelled';
      case 'task.review': {
        const expectedKind = body.decision === 'accept'
          ? 'task.accepted'
          : body.decision === 'request_changes'
            ? 'task.changes_requested'
            : '';
        return expectedKind !== '' && prior.kind === expectedKind;
      }
      case 'task.pause':
        return prior.kind === 'task.paused';
      case 'task.resume':
        return prior.kind === 'task.resumed';
      case 'group.members.update': {
        if (prior.kind !== 'group.members_changed') return false;
        const norm = (list: unknown[], fromObj: boolean): string[] =>
          list.map((x) => (fromObj && x && typeof x === 'object' ? str((x as Record<string, unknown>).agent_id) : str(x))).sort();
        const hasSets = (Array.isArray(b.add) || Array.isArray(b.remove));
        if (!hasSets) return true;
        const priorAdd = Array.isArray(b.add) ? norm(b.add, false) : [];
        const priorRemove = Array.isArray(b.remove) ? norm(b.remove, false) : [];
        const reqAdd = Array.isArray(body.add) ? norm(body.add, true) : [];
        const reqRemove = Array.isArray(body.remove) ? norm(body.remove, false) : [];
        return JSON.stringify(priorAdd) === JSON.stringify(reqAdd)
          && JSON.stringify(priorRemove) === JSON.stringify(reqRemove);
      }
      default:
        return false;
    }
  }
}
