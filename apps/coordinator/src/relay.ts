import {
  type ActionResult,
  failWith,
  invalidInput,
  isNonNegativeInt,
  runStoreAction,
  type SupabaseRest,
  SupabaseRestError,
  UUID_RE,
} from './supabase_rest.ts';

interface RelayRow {
  id: number;
  from_device_id: string;
  to_device_id: string;
  envelope_id: string;
  kind: string;
  payload_b64: string;
  created_at: number;
  expires_at: number;
}

const RELAY_SELECT = 'id,from_device_id,to_device_id,envelope_id,kind,payload_b64,created_at,expires_at';

export class RelayChannel {
  private rest: SupabaseRest;
  private pullCount = 0;

  constructor(rest: SupabaseRest) {
    this.rest = rest;
  }

  private async hasActiveDevices(userId: string, deviceIds: string[]): Promise<boolean> {
    const unique = [...new Set(deviceIds)];
    const list = unique.map((id) => encodeURIComponent(id)).join(',');
    const rows = await this.rest.get<{ id: string }[]>(
      `/devices?id=in.(${list})&user_id=eq.${encodeURIComponent(userId)}&revoked_at=is.null&select=id`,
    );
    return rows.length === unique.length;
  }

  push(userId: string, body: Record<string, unknown>): Promise<ActionResult> {
    return runStoreAction(async () => {
      const fromId = body.from_device_id;
      const toId = body.to_device_id;
      if (typeof fromId !== 'string' || !UUID_RE.test(fromId)) return invalidInput('from_device_id must be a UUID');
      if (typeof toId !== 'string' || !UUID_RE.test(toId)) return invalidInput('to_device_id must be a UUID');
      if (!(await this.hasActiveDevices(userId, [fromId, toId]))) {
        return failWith(403, 'INVALID_DEVICE', 'from_device_id or to_device_id is not an active device of this user');
      }

      const envelopeId = body.envelope_id;
      if (typeof envelopeId !== 'string' || envelopeId.length < 1 || envelopeId.length > 80) {
        return invalidInput('envelope_id must be a string of 1..80 characters');
      }
      const kind = body.kind;
      if (typeof kind !== 'string' || !/^[a-z0-9_.-]{1,32}$/.test(kind)) {
        return invalidInput('kind must match ^[a-z0-9_.-]{1,32}$');
      }
      const payload = body.payload_b64;
      if (typeof payload !== 'string' || payload.length === 0 || payload.length > 350000 || !/^[A-Za-z0-9+/=_-]*$/.test(payload)) {
        return invalidInput('payload_b64 must be base64 of length 1..350000');
      }

      let ttl = 60;
      if (body.ttl_secs !== undefined && body.ttl_secs !== null) {
        if (typeof body.ttl_secs !== 'number' || !Number.isFinite(body.ttl_secs)) {
          return invalidInput('ttl_secs must be a finite number');
        }
        ttl = Math.min(300, Math.max(5, Math.trunc(body.ttl_secs)));
      }

      const now = Math.floor(Date.now() / 1000);
      const row = {
        user_id: userId,
        from_device_id: fromId,
        to_device_id: toId,
        envelope_id: envelopeId,
        kind,
        payload_b64: payload,
        created_at: now,
        expires_at: now + ttl,
      };

      try {
        const inserted = await this.rest.post<{ id: number }[]>('/relay_envelopes', row, 'return=representation');
        if (!inserted.length) return failWith(502, 'STORE_ERROR', 'insert returned no row');
        return { status: 201, body: { ok: true, id: inserted[0].id, deduplicated: false } };
      } catch (err) {
        if (err instanceof SupabaseRestError && (err.status === 409 || err.code === '23505')) {
          const existing = await this.rest.get<{ id: number }[]>(
            `/relay_envelopes?user_id=eq.${encodeURIComponent(userId)}&from_device_id=eq.${encodeURIComponent(fromId)}&envelope_id=eq.${encodeURIComponent(envelopeId)}&select=id&limit=1`,
          );
          if (existing.length) {
            return { status: 200, body: { ok: true, id: existing[0].id, deduplicated: true } };
          }
        }
        throw err;
      }
    });
  }

  pull(userId: string, body: Record<string, unknown>): Promise<ActionResult> {
    return runStoreAction(async () => {
      const deviceId = body.device_id;
      if (typeof deviceId !== 'string' || !UUID_RE.test(deviceId)) {
        return invalidInput('device_id must be a UUID');
      }
      if (!(await this.hasActiveDevices(userId, [deviceId]))) {
        return failWith(403, 'INVALID_DEVICE', 'device_id is not an active device of this user');
      }

      let afterId = 0;
      if (body.after_id !== undefined && body.after_id !== null) {
        if (!isNonNegativeInt(body.after_id)) return invalidInput('after_id must be an integer >= 0');
        afterId = body.after_id;
      }
      let limit = 100;
      if (body.limit !== undefined && body.limit !== null) {
        if (typeof body.limit !== 'number' || !Number.isFinite(body.limit)) {
          return invalidInput('limit must be a finite number');
        }
        limit = Math.min(200, Math.max(1, Math.trunc(body.limit)));
      }
      let waitMs = 0;
      if (body.wait_ms !== undefined && body.wait_ms !== null) {
        if (typeof body.wait_ms !== 'number' || !Number.isFinite(body.wait_ms)) {
          return invalidInput('wait_ms must be a finite number');
        }
        waitMs = Math.min(8000, Math.max(0, Math.trunc(body.wait_ms)));
      }

      this.pullCount += 1;
      if (this.pullCount % 50 === 0) {
        const cleanupNow = Math.floor(Date.now() / 1000);
        void this.rest
          .del(`/relay_envelopes?user_id=eq.${encodeURIComponent(userId)}&expires_at=lt.${cleanupNow}`)
          .catch(() => {});
      }

      const deadline = Date.now() + waitMs;
      let rows: RelayRow[] = [];
      for (;;) {
        const nowSec = Math.floor(Date.now() / 1000);
        rows = await this.rest.get<RelayRow[]>(
          `/relay_envelopes?user_id=eq.${encodeURIComponent(userId)}&to_device_id=eq.${encodeURIComponent(deviceId)}&id=gt.${afterId}&expires_at=gt.${nowSec}&order=id.asc&limit=${limit}&select=${RELAY_SELECT}`,
        );
        if (rows.length > 0 || Date.now() >= deadline) break;
        await new Promise((resolve) => setTimeout(resolve, 300));
      }

      const nowSec = Math.floor(Date.now() / 1000);
      return {
        status: 200,
        body: {
          ok: true,
          cursor: rows.length ? rows[rows.length - 1].id : afterId,
          envelopes: rows,
          server_time: nowSec,
        },
      };
    });
  }
}
