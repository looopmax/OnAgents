import {
  type ActionResult,
  failWith,
  invalidInput,
  isNonNegativeInt,
  isPlainObject,
  runStoreAction,
  type SupabaseRest,
  UUID_RE,
} from './supabase_rest.ts';

interface SessionInput {
  session_uid: string;
  origin_device_id: string;
  latest_task: number;
  accepted: number;
  compacted: number;
  sequence: number;
  memory: string | null;
  updated_at: number;
}

interface EventInput {
  session_uid: string;
  seq: number;
  task_id: number;
  revision: number;
  kind: number;
  step: number;
  created: number;
  attempt: number;
  draft: number;
  task_data: Record<string, unknown>;
}

const SESSION_SELECT = 'session_uid,origin_device_id,latest_task,accepted,compacted,sequence,memory,updated_at';
const EVENT_SELECT = 'id,origin_device_id,session_uid,seq,task_id,revision,kind,step,created,attempt,draft,task_data';

export class SessionSync {
  private rest: SupabaseRest;

  constructor(rest: SupabaseRest) {
    this.rest = rest;
  }

  push(userId: string, body: Record<string, unknown>): Promise<ActionResult> {
    return runStoreAction(async () => {
      const deviceId = body.device_id;
      if (typeof deviceId !== 'string' || !UUID_RE.test(deviceId)) {
        return invalidInput('device_id must be a UUID');
      }
      const devices = await this.rest.get<{ id: string }[]>(
        `/devices?id=eq.${encodeURIComponent(deviceId)}&user_id=eq.${encodeURIComponent(userId)}&revoked_at=is.null&select=id&limit=1`,
      );
      if (!devices.length) return failWith(403, 'INVALID_DEVICE', 'device_id is not an active device of this user');

      const rawSessions = body.sessions === undefined ? [] : body.sessions;
      if (!Array.isArray(rawSessions) || rawSessions.length > 50) {
        return invalidInput('sessions must be an array of at most 50 items');
      }
      const rawEvents = body.events === undefined ? [] : body.events;
      if (!Array.isArray(rawEvents) || rawEvents.length > 5000) {
        return invalidInput('events must be an array of at most 5000 items');
      }

      const now = Math.floor(Date.now() / 1000);
      const sessions: SessionInput[] = [];
      for (const item of rawSessions) {
        if (!isPlainObject(item)) return invalidInput('each session must be an object');
        if (typeof item.session_uid !== 'string' || !/^[A-Za-z0-9_-]{1,128}$/.test(item.session_uid)) {
          return invalidInput('session_uid must match ^[A-Za-z0-9_-]{1,128}$');
        }
        if (item.origin_device_id !== deviceId) {
          return failWith(403, 'DEVICE_MISMATCH', 'origin_device_id must equal device_id for session.push');
        }
        const nums: number[] = [];
        for (const key of ['latest_task', 'accepted', 'compacted', 'sequence'] as const) {
          const value = item[key] === undefined ? 0 : item[key];
          if (!isNonNegativeInt(value)) return invalidInput(`${key} must be a non-negative integer`);
          nums.push(value);
        }
        if (item.memory !== undefined && item.memory !== null && typeof item.memory !== 'string') {
          return invalidInput('memory must be a string or null');
        }
        if (item.updated_at !== undefined && item.updated_at !== null && !isNonNegativeInt(item.updated_at)) {
          return invalidInput('updated_at must be a non-negative integer');
        }
        sessions.push({
          session_uid: item.session_uid,
          origin_device_id: deviceId,
          latest_task: nums[0],
          accepted: nums[1],
          compacted: nums[2],
          sequence: nums[3],
          memory: (item.memory as string | undefined | null) ?? null,
          updated_at: (item.updated_at as number | undefined | null) ?? now,
        });
      }

      const events: EventInput[] = [];
      for (const item of rawEvents) {
        if (!isPlainObject(item)) return invalidInput('each event must be an object');
        if (typeof item.session_uid !== 'string' || !/^[A-Za-z0-9_-]{1,128}$/.test(item.session_uid)) {
          return invalidInput('event session_uid must match ^[A-Za-z0-9_-]{1,128}$');
        }
        const nums: number[] = [];
        for (const key of ['seq', 'task_id', 'revision', 'kind', 'step', 'created', 'attempt', 'draft'] as const) {
          if (!isNonNegativeInt(item[key])) return invalidInput(`${key} must be a non-negative integer`);
          nums.push(item[key] as number);
        }
        if (!isPlainObject(item.task_data)) return invalidInput('task_data must be a JSON object');
        events.push({
          session_uid: item.session_uid,
          seq: nums[0],
          task_id: nums[1],
          revision: nums[2],
          kind: nums[3],
          step: nums[4],
          created: nums[5],
          attempt: nums[6],
          draft: nums[7],
          task_data: item.task_data,
        });
      }

      if (sessions.length > 0) {
        const rows = sessions.map((s) => ({ ...s, user_id: userId }));
        await this.rest.post('/agent_sessions?on_conflict=user_id,session_uid', rows, 'resolution=merge-duplicates,return=minimal');
      }

      for (let i = 0; i < events.length; i += 500) {
        const chunk = events.slice(i, i + 500).map((e) => ({ ...e, user_id: userId, origin_device_id: deviceId }));
        await this.rest.post(
          '/agent_session_events?on_conflict=user_id,session_uid,seq',
          chunk,
          'resolution=ignore-duplicates,return=minimal',
        );
      }

      return { status: 200, body: { ok: true, pushed_sessions: sessions.length, pushed_events: events.length } };
    });
  }

  pull(userId: string, body: Record<string, unknown>): Promise<ActionResult> {
    return runStoreAction(async () => {
      let afterId = 0;
      if (body.after_id !== undefined && body.after_id !== null) {
        if (!isNonNegativeInt(body.after_id)) return invalidInput('after_id must be an integer >= 0');
        afterId = body.after_id;
      }
      let limit = 200;
      if (body.limit !== undefined && body.limit !== null) {
        if (typeof body.limit !== 'number' || !Number.isFinite(body.limit)) {
          return invalidInput('limit must be a finite number');
        }
        limit = Math.min(500, Math.max(1, Math.trunc(body.limit)));
      }

      let originFilter = '';
      if (body.device_id !== undefined && body.device_id !== null && body.device_id !== '') {
        if (typeof body.device_id !== 'string' || !UUID_RE.test(body.device_id)) {
          return invalidInput('device_id must be a UUID when provided');
        }
        originFilter = `&origin_device_id=neq.${encodeURIComponent(body.device_id)}`;
      }

      const uidFilter = `user_id=eq.${encodeURIComponent(userId)}`;
      const [events, sessions] = await Promise.all([
        this.rest.get<Record<string, unknown>[]>(
          `/agent_session_events?${uidFilter}&id=gt.${afterId}&order=id.asc&limit=${limit}&select=${EVENT_SELECT}${originFilter}`,
        ),
        this.rest.get<Record<string, unknown>[]>(
          `/agent_sessions?${uidFilter}&order=updated_at.desc&limit=200&select=${SESSION_SELECT}${originFilter}`,
        ),
      ]);

      return {
        status: 200,
        body: {
          ok: true,
          cursor: events.length ? (events[events.length - 1].id as number) : afterId,
          events,
          sessions,
          server_time: Math.floor(Date.now() / 1000),
        },
      };
    });
  }
}
