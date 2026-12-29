import type {
  AgentRow,
  ArtifactRow,
  CommitRequest,
  CommitResponse,
  DeviceRow,
  EventRow,
  GroupRow,
  MemberRow,
  StepRow,
  TaskRow,
} from '../src/types.ts';
import type { GroupStore } from '../src/store.ts';

export class MemoryGroupStore implements GroupStore {
  groups: GroupRow[] = [];
  members: MemberRow[] = [];
  events: EventRow[] = [];
  tasks: TaskRow[] = [];
  steps: StepRow[] = [];
  artifacts: ArtifactRow[] = [];
  devices: DeviceRow[] = [];
  agents: AgentRow[] = [];
  private seqGen = 0;

  seedDevice(userId: string, certChar = 'a'): DeviceRow {
    const d: DeviceRow = {
      id: `dev-${this.devices.length + 1}`,
      user_id: userId,
      name: `dev-${this.devices.length + 1}`,
      cert_sha256: certChar.repeat(64),
      revoked_at: null,
    };
    this.devices.push(d);
    return d;
  }

  seedAgent(userId: string, deviceId: string, agentKey: string): AgentRow {
    const a: AgentRow = { id: `ag-${this.agents.length + 1}`, user_id: userId, device_id: deviceId, agent_key: agentKey, name: agentKey };
    this.agents.push(a);
    return a;
  }

  async listGroups(userId: string): Promise<GroupRow[]> {
    return this.groups.filter((g) => g.user_id === userId).map((g) => ({ ...g }));
  }

  async getGroup(userId: string, groupId: string): Promise<GroupRow | null> {
    const g = this.groups.find((x) => x.user_id === userId && x.group_id === groupId);
    return g ? { ...g } : null;
  }

  async createGroup(userId: string, input: { space_id: string; group_id: string; name: string }): Promise<GroupRow> {
    if (this.groups.some((g) => g.user_id === userId && g.group_id === input.group_id)) {
      throw new Error('23505 duplicate group');
    }
    const now = 1700000000;
    const row: GroupRow = {
      id: `g-${this.groups.length + 1}`,
      user_id: userId,
      space_id: input.space_id,
      group_id: input.group_id,
      name: input.name,
      coordinator_device_id: null,
      lead_agent_id: null,
      membership_version: 1,
      revision: 1,
      last_seq: 0,
      created_at: now,
      updated_at: now,
    };
    this.groups.push(row);
    return { ...row };
  }

  async listActiveMembers(userId: string, groupId: string): Promise<MemberRow[]> {
    return this.members.filter((m) => m.user_id === userId && m.group_id === groupId && m.left_at === null).map((m) => ({ ...m }));
  }

  async listTasks(userId: string, groupId: string): Promise<TaskRow[]> {
    return this.tasks.filter((t) => t.user_id === userId && t.group_id === groupId).map((t) => ({ ...t }));
  }

  async listSteps(userId: string, groupId: string): Promise<StepRow[]> {
    return this.steps.filter((s) => s.user_id === userId && s.group_id === groupId).map((s) => ({ ...s }));
  }

  async listArtifacts(userId: string, groupId: string): Promise<ArtifactRow[]> {
    return this.artifacts.filter((a) => a.user_id === userId && a.group_id === groupId).map((a) => ({ ...a }));
  }

  async listEvents(userId: string, groupId: string, sinceSeq: number, limit: number): Promise<EventRow[]> {
    return this.events
      .filter((e) => e.user_id === userId && e.group_id === groupId && e.seq > sinceSeq)
      .sort((a, b) => a.seq - b.seq)
      .slice(0, limit)
      .map((e) => ({ ...e }));
  }

  async getEventByCommand(userId: string, groupId: string, commandId: string): Promise<EventRow | null> {
    const e = this.events.find((x) => x.user_id === userId && x.group_id === groupId && x.command_id === commandId);
    return e ? { ...e } : null;
  }

  async getEventById(userId: string, groupId: string, eventId: string): Promise<EventRow | null> {
    const e = this.events.find((x) => x.user_id === userId && x.group_id === groupId && x.event_id === eventId);
    return e ? { ...e } : null;
  }

  async getDevice(userId: string, deviceId: string): Promise<DeviceRow | null> {
    const d = this.devices.find((x) => x.id === deviceId && x.user_id === userId);
    return d ? { ...d } : null;
  }

  async getAgentOnDevice(userId: string, deviceId: string, agentKey: string): Promise<AgentRow | null> {
    const a = this.agents.find((x) => x.user_id === userId && x.device_id === deviceId && x.agent_key === agentKey);
    return a ? { ...a } : null;
  }

  async sweepExpired(limit = 100): Promise<unknown> {
    const now = Math.floor(Date.now() / 1000);
    const bounded = Math.max(1, Math.min(Math.floor(limit) || 100, 500));
    const out = [];
    const taskCandidates = this.tasks.filter((x) => x.status === 'running' && x.lease_expires_at !== null && x.lease_expires_at < now);
    for (const t of taskCandidates) {
      if (out.length >= bounded) break;
      const hasLiveRunningStep = this.steps.some((s) => s.task_id === t.task_id && s.epoch === t.epoch
        && s.status === 'running' && s.lease_expires_at !== null && s.lease_expires_at >= now);
      if (hasLiveRunningStep) continue;
      const g = this.groups.find((x) => x.user_id === t.user_id && x.group_id === t.group_id)!;
      const oldEpoch = t.epoch;
      t.status = 'queued';
      t.epoch += 1;
      t.claimed_by_device_id = null;
      t.lease_expires_at = null;
      t.revision += 1;
      const oldSteps = this.steps.filter((s) => s.task_id === t.task_id && s.epoch === oldEpoch);
      for (const s of oldSteps) {
        this.steps.push({
          ...s, id: `st-${++this.seqGen}`, epoch: t.epoch, attempt: 1, status: 'pending',
          lease_expires_at: null, claimed_by_device_id: null, result: {},
        });
        if (s.status === 'pending' || s.status === 'assigned' || s.status === 'running') s.status = 'failed';
      }
      const ev = this.pushEvent(g, {
        event_id: `ev-${++this.seqGen}`,
        task_id: t.task_id,
        sender_kind: 'system',
        sender_id: 'coordinator',
        kind: 'task.requeued',
        body: { task_id: t.task_id, from_epoch: oldEpoch, to_epoch: t.epoch, reason: 'lease_expired' },
      });
      g.last_seq += 1;
      g.revision += 1;
      out.push({ task: { ...t }, event: ev });
    }

    const stepOut = [];
    for (const s of this.steps) {
      if (stepOut.length >= bounded) break;
      if ((s.status !== 'assigned' && s.status !== 'running') || s.lease_expires_at === null || s.lease_expires_at >= now) continue;
      const t = this.tasks.find((x) => x.user_id === s.user_id && x.group_id === s.group_id && x.task_id === s.task_id);
      if (!t || t.status !== 'running' || s.epoch !== t.epoch || t.lease_expires_at === null || t.lease_expires_at < now) continue;
      const g = this.groups.find((x) => x.user_id === s.user_id && x.group_id === s.group_id)!;
      const fromAttempt = s.attempt;
      s.status = 'pending';
      s.claimed_by_device_id = null;
      s.lease_expires_at = null;
      s.attempt += 1;
      const ev = this.pushEvent(g, {
        event_id: `ev-${++this.seqGen}`,
        task_id: t.task_id,
        sender_kind: 'system',
        sender_id: 'coordinator',
        kind: 'task.step_lease_expired',
        body: { task_id: t.task_id, step_id: s.step_id, epoch: s.epoch, from_attempt: fromAttempt, to_attempt: s.attempt, reason: 'step_lease_expired' },
      });
      g.last_seq += 1;
      g.revision += 1;
      stepOut.push({ step: { ...s }, event: ev });
    }

    return { ok: true, requeued: out, step_leases_reset: stepOut };
  }

  private pushEvent(g: GroupRow, spec: NonNullable<CommitRequest['event']>, newMv?: number): EventRow {
    const row: EventRow = {
      id: ++this.seqGen,
      user_id: g.user_id,
      group_id: g.group_id,
      seq: g.last_seq + 1,
      event_id: spec.event_id,
      task_id: spec.task_id ?? null,
      sender_kind: spec.sender_kind,
      sender_id: spec.sender_id,
      sender_device_id: spec.sender_device_id ?? null,
      kind: spec.kind,
      reply_to: spec.reply_to ?? null,
      command_id: spec.command_id ?? null,
      membership_version: newMv ?? g.membership_version,
      body: structuredClone(spec.body ?? {}),
      created_at: 1700000000,
    };
    this.events.push(row);
    return row;
  }

  async commit(req: CommitRequest): Promise<CommitResponse> {
    const g = this.groups.find((x) => x.user_id === req.user_id && x.group_id === req.group_id);
    if (!g) return { ok: false, code: 'GROUP_NOT_FOUND' };
    const ev = req.event ?? null;

    const stripLease = (b: Record<string, unknown>) => {
      const c = { ...b };
      delete c.lease_expires_at;
      return c;
    };
    if (ev?.command_id) {
      const prior = this.events.find((e) => e.user_id === req.user_id && e.group_id === req.group_id && e.command_id === ev.command_id);
      if (prior) {
        if (prior.kind !== ev.kind || prior.sender_kind !== ev.sender_kind || prior.sender_id !== ev.sender_id
          || (prior.task_id ?? '') !== (ev.task_id ?? '')
          || JSON.stringify(stripLease(prior.body)) !== JSON.stringify(stripLease(ev.body ?? {}))) {
          return { ok: false, code: 'COMMAND_CONFLICT', event: prior };
        }
        return { ok: true, deduplicated: true, seq: prior.seq, membership_version: g.membership_version, group_revision: g.revision, event: prior };
      }
    }

    if (req.expected_group_revision != null && g.revision !== req.expected_group_revision) {
      return { ok: false, code: 'REVISION_CONFLICT', current_revision: g.revision };
    }
    if (req.expected_membership_version != null && g.membership_version !== req.expected_membership_version) {
      return { ok: false, code: 'MEMBERSHIP_CONFLICT' };
    }
    if (ev?.sender_device_id && !this.devices.some((d) => d.id === ev.sender_device_id && d.user_id === req.user_id && d.revoked_at === null)) {
      return { ok: false, code: 'INVALID_SENDER_DEVICE' };
    }
    if (ev?.sender_kind === 'user' && ev.sender_id !== req.user_id) return { ok: false, code: 'SENDER_MISMATCH' };

    for (const m of req.member_ops ?? []) {
      if (m.op === 'upsert' && !this.devices.some((d) => d.id === m.host_device_id && d.user_id === req.user_id && d.revoked_at === null)) {
        return { ok: false, code: 'INVALID_HOST_DEVICE' };
      }
    }

    for (const t of req.task_ops ?? []) {
      const existing = this.tasks.find((x) => x.user_id === req.user_id && x.group_id === req.group_id && x.task_id === t.task_id);
      if (t.op === 'insert' && existing) return { ok: false, code: 'TASK_EXISTS' };
      if (t.op !== 'insert') {
        if (!existing) return { ok: false, code: 'TASK_NOT_FOUND' };
        if (t.expected_revision != null && existing.revision !== t.expected_revision) {
          return { ok: false, code: 'TASK_REVISION_CONFLICT', task: { ...existing } };
        }
        if (t.expected_epoch != null && existing.epoch !== t.expected_epoch) {
          return { ok: false, code: 'STALE_EPOCH', task: { ...existing } };
        }
        if (t.op === 'lease' && (existing.status !== 'running' || existing.claimed_by_device_id !== t.expected_device_id)) {
          return { ok: false, code: 'LEASE_LOST', task: { ...existing } };
        }
      }
    }

    for (const s of req.step_ops ?? []) {
      const ex = this.steps.find((x) => x.task_id === s.task_id && x.epoch === s.epoch && x.step_id === s.step_id && x.attempt === (s.attempt ?? 1));
      if (s.op === 'insert' && ex) return { ok: false, code: 'STEP_EXISTS' };
      if (s.op === 'update') {
        if (!ex) return { ok: false, code: 'STEP_NOT_FOUND' };
        if (s.expected_status && ex.status !== s.expected_status) return { ok: false, code: 'STEP_CONFLICT' };
      }
    }

    const newMv = g.membership_version + (req.bump_membership ? 1 : 0);
    for (const m of req.member_ops ?? []) {
      let row = this.members.find((x) => x.user_id === req.user_id && x.group_id === req.group_id && x.agent_id === m.agent_id);
      if (!row) {
        row = { id: `m-${++this.seqGen}`, user_id: req.user_id, group_id: req.group_id, agent_id: m.agent_id, host_device_id: m.host_device_id!, duty: m.duty ?? 'member', joined_seq: 0, membership_version: newMv, left_at: null };
        this.members.push(row);
      }
      if (m.op === 'upsert') {
        row.host_device_id = m.host_device_id!;
        row.duty = m.duty ?? 'member';
        row.left_at = null;
      } else {
        row.left_at = 1700000000;
      }
      row.membership_version = newMv;
    }

    const touchedTasks: TaskRow[] = [];
    let lastTask: TaskRow | null = null;
    for (const t of req.task_ops ?? []) {
      if (t.op === 'insert') {
        const row: TaskRow = {
          id: `t-${++this.seqGen}`, user_id: req.user_id, group_id: req.group_id, task_id: t.task_id,
          goal: t.goal!, acceptance: t.acceptance ?? '', status: t.status ?? 'queued',
          assignee_agent_id: t.assignee_agent_id ?? null, membership_version: newMv, epoch: t.epoch ?? 1,
          revision: 1, claimed_by_device_id: t.claimed_by_device_id ?? null, lease_expires_at: t.lease_expires_at ?? null,
          created_at: 1700000000, updated_at: 1700000000,
        };
        this.tasks.push(row);
        touchedTasks.push(row);
        lastTask = row;
      } else {
        const row = this.tasks.find((x) => x.task_id === t.task_id && x.user_id === req.user_id)!;
        if (t.op === 'lease') {
          row.lease_expires_at = t.lease_expires_at ?? null;
        } else {
          const p = t.patch ?? {};
          if ('status' in p) row.status = p.status as TaskRow['status'];
          if ('assignee_agent_id' in p) row.assignee_agent_id = (p.assignee_agent_id as string | null) || null;
          if ('epoch' in p) row.epoch = Number(p.epoch);
          if ('membership_version' in p) row.membership_version = Number(p.membership_version);
          else row.membership_version = newMv;
          if ('claimed_by_device_id' in p) row.claimed_by_device_id = (p.claimed_by_device_id as string | null) || null;
          if ('lease_expires_at' in p) row.lease_expires_at = p.lease_expires_at === null || p.lease_expires_at === '' ? null : Number(p.lease_expires_at);
          row.revision += 1;
        }
        lastTask = row;
      }
    }

    const touchedSteps: StepRow[] = [];
    for (const s of req.step_ops ?? []) {
      let row = this.steps.find((x) => x.task_id === s.task_id && x.epoch === s.epoch && x.step_id === s.step_id && x.attempt === (s.attempt ?? 1));
      if (s.op === 'insert') {
        row = {
          id: `s-${++this.seqGen}`, user_id: req.user_id, group_id: req.group_id, task_id: s.task_id,
          step_id: s.step_id, epoch: s.epoch, attempt: s.attempt ?? 1, assignee_agent_id: s.assignee_agent_id!,
          depends_on: s.depends_on ?? [], status: s.status ?? 'pending', deadline_at: s.deadline_at ?? null,
          lease_expires_at: s.lease_expires_at ?? null, claimed_by_device_id: s.claimed_by_device_id ?? null, result: s.result ?? {},
        };
        this.steps.push(row);
      } else {
        const p = s.patch ?? {};
        if ('status' in p) row!.status = p.status as StepRow['status'];
        if ('assignee_agent_id' in p) row!.assignee_agent_id = String(p.assignee_agent_id);
        if ('result' in p) row!.result = p.result as Record<string, unknown>;
        if ('deadline_at' in p) row!.deadline_at = p.deadline_at === null || p.deadline_at === '' ? null : Number(p.deadline_at);
        if ('lease_expires_at' in p) row!.lease_expires_at = p.lease_expires_at === null || p.lease_expires_at === '' ? null : Number(p.lease_expires_at);
        if ('claimed_by_device_id' in p) row!.claimed_by_device_id = (p.claimed_by_device_id as string | null) || null;
      }
      touchedSteps.push(row!);
    }

    let artOut: ArtifactRow | null = null;
    if (req.artifact_op) {
      const a = req.artifact_op;
      if (a.op === 'insert_version') {
        const existing = this.artifacts.filter((x) => x.artifact_id === a.artifact_id && x.group_id === req.group_id);
        const maxVer = existing.reduce((m, x) => Math.max(m, x.version), 0);
        artOut = {
          id: `ar-${++this.seqGen}`, user_id: req.user_id, group_id: req.group_id, task_id: a.task_id ?? null,
          artifact_id: a.artifact_id, version: maxVer + 1, parent_version: maxVer || null, title: a.title ?? '',
          content_hash: a.content_hash ?? '', uri: a.uri ?? '', citations: a.citations ?? [], open_issues: a.open_issues ?? [],
          status: (a.status as ArtifactRow['status']) ?? 'submitted',
        };
        this.artifacts.push(artOut);
      } else {
        const row = this.artifacts.find((x) => x.artifact_id === a.artifact_id && x.version === a.version && x.group_id === req.group_id);
        if (row) {
          row.status = a.status as ArtifactRow['status'];
          artOut = { ...row };
        }
      }
    }

    let evRow: EventRow | null = null;
    if (ev) {
      evRow = this.pushEvent(g, ev, newMv);
      g.last_seq += 1;
      g.revision += 1;
    }
    g.membership_version = newMv;
    if (req.lead_agent_id !== undefined) g.lead_agent_id = req.lead_agent_id;

    return {
      ok: true, deduplicated: false, seq: g.last_seq, membership_version: newMv, group_revision: g.revision,
      event: evRow, task: lastTask ? { ...lastTask } : null, tasks: touchedTasks.map((t) => ({ ...t })),
      steps: touchedSteps.map((s) => ({ ...s })), artifact: artOut,
    };
  }
}
