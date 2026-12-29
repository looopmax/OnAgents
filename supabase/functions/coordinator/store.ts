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
} from './types.ts';

export interface GroupStore {
  listGroups(userId: string): Promise<GroupRow[]>;
  getGroup(userId: string, groupId: string): Promise<GroupRow | null>;
  createGroup(userId: string, input: { space_id: string; group_id: string; name: string }): Promise<GroupRow>;
  listActiveMembers(userId: string, groupId: string): Promise<MemberRow[]>;
  listTasks(userId: string, groupId: string): Promise<TaskRow[]>;
  listSteps(userId: string, groupId: string): Promise<StepRow[]>;
  listArtifacts(userId: string, groupId: string): Promise<ArtifactRow[]>;
  listEvents(userId: string, groupId: string, sinceSeq: number, limit: number): Promise<EventRow[]>;
  getEventByCommand(userId: string, groupId: string, commandId: string): Promise<EventRow | null>;
  getEventById(userId: string, groupId: string, eventId: string): Promise<EventRow | null>;
  getDevice(userId: string, deviceId: string): Promise<DeviceRow | null>;
  getAgentOnDevice(userId: string, deviceId: string, agentKey: string): Promise<AgentRow | null>;
  commit(req: CommitRequest): Promise<CommitResponse>;
  sweepExpired(limit?: number): Promise<unknown>;
}

export class StoreHttpError extends Error {
  status: number;
  payload: unknown;

  constructor(status: number, payload: unknown) {
    super(`Store request failed (${status}): ${JSON.stringify(payload).slice(0, 400)}`);
    this.name = 'StoreHttpError';
    this.status = status;
    this.payload = payload;
  }

  get code(): string | undefined {
    if (this.payload && typeof this.payload === 'object' && 'code' in this.payload) {
      const code = (this.payload as { code?: unknown }).code;
      return typeof code === 'string' ? code : undefined;
    }
    return undefined;
  }
}

export class HttpGroupStore implements GroupStore {
  private baseUrl: string;
  private serviceKey: string;
  private fetchImpl: typeof fetch;

  constructor(options: { supabaseUrl: string; serviceKey: string; fetchImpl?: typeof fetch }) {
    this.baseUrl = options.supabaseUrl.replace(/\/+$/, '');
    this.serviceKey = options.serviceKey;
    this.fetchImpl = options.fetchImpl ?? fetch;
  }

  private headers(extra?: Record<string, string>): Record<string, string> {
    return {
      apikey: this.serviceKey,
      Authorization: `Bearer ${this.serviceKey}`,
      'Content-Type': 'application/json',
      ...extra,
    };
  }

  private async request<T>(method: string, path: string, body?: unknown, prefer?: string): Promise<T> {
    const headers = this.headers(prefer ? { Prefer: prefer } : undefined);
    const res = await this.fetchImpl(`${this.baseUrl}/rest/v1${path}`, {
      method,
      headers,
      redirect: 'error',
      signal: AbortSignal.timeout(15_000),
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    const text = await res.text();
    let parsed: unknown = null;
    if (text) {
      try {
        parsed = JSON.parse(text);
      } catch {
        parsed = { raw: text };
      }
    }
    if (!res.ok) throw new StoreHttpError(res.status, parsed);
    return parsed as T;
  }

  private async getOne<T>(path: string): Promise<T | null> {
    const rows = await this.request<T[]>('GET', path);
    return rows.length > 0 ? rows[0] : null;
  }

  private groupScope(userId: string, groupId: string): string {
    return `user_id=eq.${encodeURIComponent(userId)}&group_id=eq.${encodeURIComponent(groupId)}`;
  }

  listGroups(userId: string): Promise<GroupRow[]> {
    return this.request('GET', `/groups?user_id=eq.${encodeURIComponent(userId)}&select=*&order=updated_at.desc&limit=200`);
  }

  getGroup(userId: string, groupId: string): Promise<GroupRow | null> {
    return this.getOne(`/groups?${this.groupScope(userId, groupId)}&select=*&limit=1`);
  }

  async createGroup(userId: string, input: { space_id: string; group_id: string; name: string }): Promise<GroupRow> {
    const rows = await this.request<GroupRow[]>(
      'POST',
      '/groups',
      { user_id: userId, space_id: input.space_id, group_id: input.group_id, name: input.name, coordinator_device_id: null },
      'return=representation',
    );
    return rows[0];
  }

  listActiveMembers(userId: string, groupId: string): Promise<MemberRow[]> {
    return this.request('GET', `/group_members?${this.groupScope(userId, groupId)}&left_at=is.null&select=*`);
  }

  private async listAllPages<T>(baseQuery: string, maxRows: number): Promise<T[]> {
    const pageSize = 1000;
    const out: T[] = [];
    for (let offset = 0; offset < maxRows; offset += pageSize) {
      const page = await this.request<T[]>('GET', `${baseQuery}&limit=${pageSize}&offset=${offset}`);
      out.push(...page);
      if (page.length < pageSize) break;
    }
    return out.length > maxRows ? out.slice(0, maxRows) : out;
  }

  listTasks(userId: string, groupId: string): Promise<TaskRow[]> {
    return this.listAllPages<TaskRow>(
      `/tasks?${this.groupScope(userId, groupId)}&select=*&order=created_at.asc,task_id.asc`,
      10_000,
    );
  }

  listSteps(userId: string, groupId: string): Promise<StepRow[]> {
    return this.listAllPages<StepRow>(
      `/task_steps?${this.groupScope(userId, groupId)}&select=*&order=task_id.asc,step_id.asc,attempt.asc`,
      20_000,
    );
  }

  listArtifacts(userId: string, groupId: string): Promise<ArtifactRow[]> {
    return this.listAllPages<ArtifactRow>(
      `/artifacts?${this.groupScope(userId, groupId)}&select=*&order=task_id.asc,version.desc,id.asc`,
      10_000,
    );
  }

  listEvents(userId: string, groupId: string, sinceSeq: number, limit: number): Promise<EventRow[]> {
    const bounded = Math.max(1, Math.min(Math.floor(limit) || 200, 1000));
    return this.request(
      'GET',
      `/group_events?${this.groupScope(userId, groupId)}&seq=gt.${Math.max(0, Math.floor(sinceSeq) || 0)}&select=*&order=seq.asc&limit=${bounded}`,
    );
  }

  getEventByCommand(userId: string, groupId: string, commandId: string): Promise<EventRow | null> {
    return this.getOne(`/group_events?${this.groupScope(userId, groupId)}&command_id=eq.${encodeURIComponent(commandId)}&select=*&limit=1`);
  }

  getEventById(userId: string, groupId: string, eventId: string): Promise<EventRow | null> {
    return this.getOne(`/group_events?${this.groupScope(userId, groupId)}&event_id=eq.${encodeURIComponent(eventId)}&select=*&limit=1`);
  }

  getDevice(userId: string, deviceId: string): Promise<DeviceRow | null> {
    return this.getOne(
      `/devices?id=eq.${encodeURIComponent(deviceId)}&user_id=eq.${encodeURIComponent(userId)}&select=*&limit=1`,
    );
  }

  getAgentOnDevice(userId: string, deviceId: string, agentKey: string): Promise<AgentRow | null> {
    return this.getOne(
      `/agents?device_id=eq.${encodeURIComponent(deviceId)}&user_id=eq.${encodeURIComponent(userId)}&agent_key=eq.${encodeURIComponent(agentKey)}&select=*&limit=1`,
    );
  }

  commit(req: CommitRequest): Promise<CommitResponse> {
    return this.request('POST', '/rpc/coordinator_commit', { req });
  }

  sweepExpired(limit = 100): Promise<unknown> {
    return this.request('POST', '/rpc/coordinator_sweep_expired', { p_limit: limit });
  }
}
