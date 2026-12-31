import test from 'node:test';
import { userToken, githubUser } from './auth_fixture.ts';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createHttpHandler } from '../src/http.ts';
import type { GroupStore } from '../src/store.ts';

const USER_A = 'aaaaaaaa-0000-0000-0000-000000000001';
const USER_B = 'bbbbbbbb-0000-0000-0000-000000000002';
const DEV_A1 = '11111111-1111-4111-8111-111111111111';
const DEV_A2 = '22222222-2222-4222-8222-222222222222';
const DEV_A_REVOKED = '33333333-3333-4333-8333-333333333333';
const DEV_B1 = '44444444-4444-4444-8444-444444444444';
const DEV_MISSING = '55555555-5555-4555-8555-555555555555';
const SERVICE_KEY = 'service-role-test-key';
const BASE_URL = 'https://proj.supabase.co';

type Row = Record<string, unknown>;

class FakeSupabase {
  tables: Record<string, Row[]> = {
    devices: [
      { id: DEV_A1, user_id: USER_A, revoked_at: null },
      { id: DEV_A2, user_id: USER_A, revoked_at: null },
      { id: DEV_A_REVOKED, user_id: USER_A, revoked_at: 1699999999 },
      { id: DEV_B1, user_id: USER_B, revoked_at: null },
    ],
    relay_envelopes: [],
    agent_sessions: [],
    agent_session_events: [],
  };
  nextIds: Record<string, number> = { relay_envelopes: 1, agent_session_events: 1 };
  calls: { method: string; table: string; url: string }[] = [];
  deletes: string[] = [];
  eventBatchSizes: number[] = [];
  failDeletes = false;

  private match(row: Row, key: string, cond: string): boolean {
    const val = row[key];
    const cmp = (a: unknown, b: string): number => {
      if (typeof a === 'number') return a - Number(b);
      return String(a ?? '').localeCompare(b);
    };
    if (cond === 'is.null') return val === null || val === undefined;
    if (cond.startsWith('eq.')) {
      const target = cond.slice(3);
      return typeof val === 'number' ? val === Number(target) : String(val) === target;
    }
    if (cond.startsWith('neq.')) {
      const target = cond.slice(4);
      return typeof val === 'number' ? val !== Number(target) : String(val) !== target;
    }
    if (cond.startsWith('gt.')) return cmp(val, cond.slice(3)) > 0;
    if (cond.startsWith('lt.')) return cmp(val, cond.slice(3)) < 0;
    if (cond.startsWith('in.(') && cond.endsWith(')')) {
      const items = cond.slice(4, -1).split(',').map((s) => s.trim());
      return items.some((item) => (typeof val === 'number' ? val === Number(item) : String(val) === item));
    }
    throw new Error(`Unsupported PostgREST filter ${key}=${cond}`);
  }

  private filterRows(rows: Row[], params: URLSearchParams): Row[] {
    let out = rows.filter((row) => {
      for (const [key, cond] of params.entries()) {
        if (['select', 'order', 'limit', 'offset', 'on_conflict'].includes(key)) continue;
        if (!this.match(row, key, cond)) return false;
      }
      return true;
    });
    const order = params.get('order');
    if (order) {
      const [col, dir] = order.split('.');
      const sign = dir === 'desc' ? -1 : 1;
      out = [...out].sort((a, b) => {
        const av = a[col] as number | string;
        const bv = b[col] as number | string;
        if (av < bv) return -sign;
        if (av > bv) return sign;
        return 0;
      });
    }
    const offset = Number(params.get('offset') ?? 0);
    if (offset) out = out.slice(offset);
    const limit = params.get('limit');
    if (limit !== null) out = out.slice(0, Number(limit));
    return out;
  }

  private project(rows: Row[], select: string | null): Row[] {
    if (!select || select === '*') return rows.map((r) => ({ ...r }));
    const cols = select.split(',').map((c) => c.trim());
    return rows.map((row) => {
      const out: Row = {};
      for (const col of cols) out[col] = row[col] ?? null;
      return out;
    });
  }

  fetchImpl = async (input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const urlStr = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url;
    const url = new URL(urlStr);
    const method = (init?.method ?? 'GET').toUpperCase();
    const headers = new Headers(init?.headers);

    if (url.pathname === '/rest/v1/rpc/onagents_github_session') return Response.json(true);
    if (url.pathname === '/auth/v1/user') {
      const auth = headers.get('authorization') ?? '';
      if (auth === `Bearer ${userToken(USER_A)}`) return Response.json(githubUser(USER_A));
      if (auth === `Bearer ${userToken(USER_B)}`) return Response.json(githubUser(USER_B));
      return Response.json({ message: 'invalid JWT' }, { status: 401 });
    }

    if (!url.pathname.startsWith('/rest/v1/')) {
      return Response.json({ message: 'not found' }, { status: 404 });
    }
    if (headers.get('apikey') !== SERVICE_KEY || headers.get('authorization') !== `Bearer ${SERVICE_KEY}`) {
      return Response.json({ code: '42501', message: 'service role key required' }, { status: 401 });
    }

    const table = url.pathname.slice('/rest/v1/'.length);
    const rows = this.tables[table];
    if (!rows) return Response.json({ code: '42P01', message: `unknown table ${table}` }, { status: 404 });

    this.calls.push({ method, table, url: urlStr });
    const params = url.searchParams;
    const prefer = headers.get('prefer') ?? '';

    if (method === 'GET') {
      const matched = this.filterRows(rows, params);
      return Response.json(this.project(matched, params.get('select')));
    }

    if (method === 'DELETE') {
      this.deletes.push(urlStr);
      if (this.failDeletes) return Response.json({ message: 'cleanup boom' }, { status: 500 });
      const keep = rows.filter((row) => !this.filterRows([row], params).length);
      this.tables[table] = keep;
      return new Response(null, { status: 204 });
    }

    if (method === 'POST') {
      const parsed = JSON.parse(String(init?.body ?? '[]')) as Row | Row[];
      const incoming = Array.isArray(parsed) ? parsed : [parsed];
      const onConflict = params.get('on_conflict');
      const conflictCols = onConflict ? onConflict.split(',') : [];
      const isMerge = prefer.includes('resolution=merge-duplicates');
      const isIgnore = prefer.includes('resolution=ignore-duplicates');
      const affected: Row[] = [];

      for (const item of incoming) {
        const keyCols = conflictCols.length
          ? conflictCols
          : table === 'relay_envelopes'
            ? ['user_id', 'from_device_id', 'envelope_id']
            : [];
        const existing = keyCols.length
          ? rows.find((r) => keyCols.every((k) => String(r[k]) === String(item[k])))
          : undefined;

        if (existing) {
          if (isIgnore) continue;
          if (isMerge) {
            Object.assign(existing, item);
            affected.push(existing);
            continue;
          }
          return Response.json(
            { code: '23505', message: 'duplicate key value violates unique constraint' },
            { status: 409 },
          );
        }

        const row: Row = { ...item };
        if (table === 'relay_envelopes' || table === 'agent_session_events') {
          row.id = this.nextIds[table]++;
        }
        rows.push(row);
        affected.push(row);
      }

      if (table === 'agent_session_events') this.eventBatchSizes.push(incoming.length);
      if (prefer.includes('return=representation')) return Response.json(affected, { status: 201 });
      return new Response(null, { status: 201 });
    }

    return Response.json({ message: 'method not allowed' }, { status: 405 });
  };
}

function setup() {
  const fake = new FakeSupabase();
  const handler = createHttpHandler({
    store: {} as unknown as GroupStore,
    supabaseUrl: BASE_URL,
    serviceKey: SERVICE_KEY,
    fetchImpl: fake.fetchImpl as typeof fetch,
  });

  const call = async (token: string | null, body: Record<string, unknown>) => {
    const headers: Record<string, string> = { 'Content-Type': 'application/json' };
    if (token !== null) headers.Authorization = `Bearer ${token}`;
    const res = await handler(
      new Request('https://edge.example/functions/v1/coordinator', {
        method: 'POST',
        headers,
        body: JSON.stringify(body),
      }),
    );
    const json = (await res.json()) as Record<string, unknown>;
    return { status: res.status, body: json };
  };

  const callA = (body: Record<string, unknown>) => call(userToken(USER_A), body);
  const callB = (body: Record<string, unknown>) => call(userToken(USER_B), body);

  return { fake, handler, call, callA, callB };
}

function validSession(sessionUid = 's_abc', overrides: Record<string, unknown> = {}): Record<string, unknown> {
  return {
    session_uid: sessionUid,
    origin_device_id: DEV_A1,
    latest_task: 1,
    accepted: 1,
    compacted: 0,
    sequence: 2,
    memory: '{"note":"hi"}',
    updated_at: 1700000000,
    ...overrides,
  };
}

function validEvent(sessionUid = 's_abc', seq = 1, overrides: Record<string, unknown> = {}): Record<string, unknown> {
  return {
    session_uid: sessionUid,
    seq,
    task_id: 10,
    revision: 1,
    kind: 2,
    step: 3,
    created: 1700000000 + seq,
    attempt: 1,
    draft: 0,
    task_data: { goal: 'build' },
    ...overrides,
  };
}

function pushRelayBody(overrides: Record<string, unknown> = {}): Record<string, unknown> {
  return {
    action: 'relay.push',
    from_device_id: DEV_A1,
    to_device_id: DEV_A2,
    envelope_id: 'e-1',
    kind: 'msg',
    payload_b64: Buffer.from('hello e2e').toString('base64'),
    ttl_secs: 60,
    ...overrides,
  };
}

test('unauthenticated and bad-token requests are rejected on all relay/session actions', async () => {
  const { call, fake } = setup();
  for (const action of ['relay.push', 'relay.pull', 'session.push', 'session.pull']) {
    const noAuth = await call(null, { action });
    assert.equal(noAuth.status, 401);
    assert.equal(noAuth.body.code, 'UNAUTHORIZED');
    const badAuth = await call('wrong-token', { action });
    assert.equal(badAuth.status, 401);
    assert.equal(badAuth.body.code, 'INVALID_TOKEN');
  }
  assert.equal(fake.calls.length, 0);

  const whoami = await call(userToken(USER_A), { action: 'net.whoami' });
  assert.equal(whoami.status, 200);
  assert.equal(whoami.body.ok, true);
});

test('relay.push validates payload, envelope_id, kind, ttl and rejects non-base64 or oversized values', async () => {
  const { callA, fake } = setup();
  const badCases: Record<string, unknown>[] = [
    pushRelayBody({ from_device_id: 'not-a-uuid' }),
    pushRelayBody({ to_device_id: '' }),
    pushRelayBody({ envelope_id: '' }),
    pushRelayBody({ envelope_id: 'x'.repeat(81) }),
    pushRelayBody({ kind: 'Invalid Kind' }),
    pushRelayBody({ kind: '' }),
    pushRelayBody({ kind: 'a'.repeat(33) }),
    pushRelayBody({ payload_b64: '' }),
    pushRelayBody({ payload_b64: 'abc!' }),
    pushRelayBody({ payload_b64: 'a'.repeat(350001) }),
    pushRelayBody({ ttl_secs: 'sixty' }),
    pushRelayBody({ ttl_secs: true }),
  ];
  for (const body of badCases) {
    const res = await callA(body);
    assert.equal(res.status, 400, JSON.stringify(body));
    assert.equal(res.body.code, 'INVALID_INPUT');
  }

  const noDeviceRows = fake.calls.filter((c) => c.table === 'relay_envelopes');
  assert.equal(noDeviceRows.length, 0);

  const clampedLow = await callA(pushRelayBody({ envelope_id: 'e-low', ttl_secs: 1 }));
  assert.equal(clampedLow.status, 201);
  const lowRow = fake.tables.relay_envelopes.find((r) => r.envelope_id === 'e-low')!;
  assert.equal(Number(lowRow.expires_at) - Number(lowRow.created_at), 5);

  const clampedHigh = await callA(pushRelayBody({ envelope_id: 'e-high', ttl_secs: 99999 }));
  assert.equal(clampedHigh.status, 201);
  const highRow = fake.tables.relay_envelopes.find((r) => r.envelope_id === 'e-high')!;
  assert.equal(Number(highRow.expires_at) - Number(highRow.created_at), 300);
});

test('relay.push enforces device ownership, active status and cross-user boundaries', async () => {
  const { callA, callB, fake } = setup();

  const otherUserTo = await callB(pushRelayBody({ from_device_id: DEV_B1, to_device_id: DEV_A2 }));
  assert.equal(otherUserTo.status, 403);
  assert.equal(otherUserTo.body.code, 'INVALID_DEVICE');

  const otherUserFrom = await callA(pushRelayBody({ from_device_id: DEV_B1, to_device_id: DEV_A2 }));
  assert.equal(otherUserFrom.status, 403);
  assert.equal(otherUserFrom.body.code, 'INVALID_DEVICE');

  const revokedFrom = await callA(pushRelayBody({ from_device_id: DEV_A_REVOKED }));
  assert.equal(revokedFrom.status, 403);
  assert.equal(revokedFrom.body.code, 'INVALID_DEVICE');

  const revokedTo = await callA(pushRelayBody({ to_device_id: DEV_A_REVOKED }));
  assert.equal(revokedTo.status, 403);
  assert.equal(revokedTo.body.code, 'INVALID_DEVICE');

  const missingDev = await callA(pushRelayBody({ to_device_id: DEV_MISSING }));
  assert.equal(missingDev.status, 403);
  assert.equal(missingDev.body.code, 'INVALID_DEVICE');

  assert.equal(fake.tables.relay_envelopes.length, 0);
});

test('relay.push deduplicates retries per (user, from_device, envelope_id) and returns same id', async () => {
  const { callA, fake } = setup();
  const first = await callA(pushRelayBody({ envelope_id: 'dup-1' }));
  assert.equal(first.status, 201);
  assert.equal(first.body.ok, true);
  assert.equal(first.body.deduplicated, false);
  const id = first.body.id as number;

  const retry = await callA(pushRelayBody({ envelope_id: 'dup-1', payload_b64: Buffer.from('changed').toString('base64') }));
  assert.equal(retry.status, 200);
  assert.equal(retry.body.deduplicated, true);
  assert.equal(retry.body.id, id);

  const stored = fake.tables.relay_envelopes.filter((r) => r.envelope_id === 'dup-1');
  assert.equal(stored.length, 1);
  assert.equal(stored[0].payload_b64, Buffer.from('hello e2e').toString('base64'));

  const fromOtherDevice = await callA(pushRelayBody({ envelope_id: 'dup-1', from_device_id: DEV_A2, to_device_id: DEV_A1 }));
  assert.equal(fromOtherDevice.status, 201);
  assert.equal(fromOtherDevice.body.deduplicated, false);
  assert.notEqual(fromOtherDevice.body.id, id);
});

test('relay.pull returns recipient envelopes in id order, respects after_id/limit, ignores expired and other users', async () => {
  const { callA, callB, fake } = setup();
  await callA(pushRelayBody({ envelope_id: 'e-1' }));
  await callA(pushRelayBody({ envelope_id: 'e-2', kind: 'ack' }));
  await callA(pushRelayBody({ envelope_id: 'e-to-other-dev', from_device_id: DEV_A2, to_device_id: DEV_A1 }));
  await callB(pushRelayBody({ envelope_id: 'e-b', from_device_id: DEV_B1, to_device_id: DEV_B1 }));

  const now = Math.floor(Date.now() / 1000);
  fake.tables.relay_envelopes.push({
    id: fake.nextIds.relay_envelopes++,
    user_id: USER_A,
    from_device_id: DEV_A1,
    to_device_id: DEV_A2,
    envelope_id: 'expired',
    kind: 'msg',
    payload_b64: 'YQ==',
    created_at: now - 100,
    expires_at: now - 5,
  });

  const pull1 = await callA({ action: 'relay.pull', device_id: DEV_A2, after_id: 0, limit: 100, wait_ms: 0 });
  assert.equal(pull1.status, 200);
  assert.equal(pull1.body.ok, true);
  const envs1 = pull1.body.envelopes as { id: number; envelope_id: string }[];
  assert.deepEqual(envs1.map((e) => e.envelope_id), ['e-1', 'e-2']);
  assert.equal(pull1.body.cursor, envs1[1].id);
  assert.equal(typeof pull1.body.server_time, 'number');
  assert.ok(!('user_id' in (envs1[0] as Record<string, unknown>)));

  const pull2 = await callA({ action: 'relay.pull', device_id: DEV_A2, after_id: envs1[0].id, limit: 1, wait_ms: 0 });
  assert.equal(pull2.status, 200);
  const envs2 = pull2.body.envelopes as { envelope_id: string }[];
  assert.deepEqual(envs2.map((e) => e.envelope_id), ['e-2']);

  const beforeCount = fake.calls.filter((c) => c.method === 'GET' && c.table === 'relay_envelopes').length;
  const pullEmpty = await callA({ action: 'relay.pull', device_id: DEV_A2, after_id: pull1.body.cursor, wait_ms: 0 });
  assert.equal(pullEmpty.status, 200);
  assert.deepEqual(pullEmpty.body.envelopes, []);
  assert.equal(pullEmpty.body.cursor, pull1.body.cursor);
  const afterCount = fake.calls.filter((c) => c.method === 'GET' && c.table === 'relay_envelopes').length;
  assert.equal(afterCount - beforeCount, 1, 'wait_ms=0 must perform exactly one query');

  const bPull = await callB({ action: 'relay.pull', device_id: DEV_B1 });
  assert.equal((bPull.body.envelopes as unknown[]).length, 1);
  const crossPull = await callB({ action: 'relay.pull', device_id: DEV_A2 });
  assert.equal(crossPull.status, 403);
  assert.equal(crossPull.body.code, 'INVALID_DEVICE');

  const aRevokedPull = await callA({ action: 'relay.pull', device_id: DEV_A_REVOKED });
  assert.equal(aRevokedPull.status, 403);
});

test('relay.pull long-polls until an envelope arrives or deadline expires', async () => {
  const { callA, fake } = setup();
  const started = Date.now();
  const pending = callA({ action: 'relay.pull', device_id: DEV_A2, after_id: 0, wait_ms: 2000 });
  await new Promise((r) => setTimeout(r, 450));
  assert.equal(fake.tables.relay_envelopes.length, 0);
  await callA(pushRelayBody({ envelope_id: 'late-msg' }));
  const got = await pending;
  assert.equal(got.status, 200);
  const envs = got.body.envelopes as { envelope_id: string; id: number }[];
  assert.equal(envs.length, 1);
  assert.equal(envs[0].envelope_id, 'late-msg');
  assert.equal(got.body.cursor, envs[0].id);

  const emptyStart = Date.now();
  const timedOut = await callA({ action: 'relay.pull', device_id: DEV_A2, after_id: 99, wait_ms: 600 });
  assert.equal(timedOut.status, 200);
  assert.deepEqual(timedOut.body.envelopes, []);
  assert.equal(timedOut.body.cursor, 99);
  assert.ok(Date.now() - emptyStart >= 500, `long poll returned too early: ${Date.now() - emptyStart}ms`);
  assert.ok(started > 0);
});

test('relay.pull opportunistically deletes expired envelopes every 50 pulls without blocking on cleanup failure', async () => {
  const { callA, fake } = setup();
  const now = Math.floor(Date.now() / 1000);
  fake.tables.relay_envelopes.push({
    id: fake.nextIds.relay_envelopes++,
    user_id: USER_A,
    from_device_id: DEV_A1,
    to_device_id: DEV_A2,
    envelope_id: 'stale',
    kind: 'msg',
    payload_b64: 'YQ==',
    created_at: now - 500,
    expires_at: now - 100,
  });

  for (let i = 0; i < 50; i++) {
    const res = await callA({ action: 'relay.pull', device_id: DEV_A2, wait_ms: 0 });
    assert.equal(res.status, 200);
  }
  await new Promise((r) => setTimeout(r, 10));
  assert.ok(fake.deletes.length >= 1, 'expected cleanup DELETE after 50 pulls');
  assert.equal(fake.tables.relay_envelopes.some((r) => r.envelope_id === 'stale'), false);

  fake.failDeletes = true;
  for (let i = 0; i < 50; i++) {
    const res = await callA({ action: 'relay.pull', device_id: DEV_A2, wait_ms: 0 });
    assert.equal(res.status, 200);
  }
});

test('session.push validates device ownership, DEVICE_MISMATCH, session_uid, numbers and task_data', async () => {
  const { callA, callB, fake } = setup();

  const bPushesForA = await callB({ action: 'session.push', device_id: DEV_A1, sessions: [validSession()] });
  assert.equal(bPushesForA.status, 403);
  assert.equal(bPushesForA.body.code, 'INVALID_DEVICE');

  const revoked = await callA({ action: 'session.push', device_id: DEV_A_REVOKED });
  assert.equal(revoked.status, 403);
  assert.equal(revoked.body.code, 'INVALID_DEVICE');

  const mismatchOther = await callA({
    action: 'session.push',
    device_id: DEV_A1,
    sessions: [validSession('s_1', { origin_device_id: DEV_A2 })],
  });
  assert.equal(mismatchOther.status, 403);
  assert.equal(mismatchOther.body.code, 'DEVICE_MISMATCH');

  const mismatchOtherUser = await callA({
    action: 'session.push',
    device_id: DEV_A1,
    sessions: [validSession('s_1', { origin_device_id: DEV_B1 })],
  });
  assert.equal(mismatchOtherUser.status, 403);
  assert.equal(mismatchOtherUser.body.code, 'DEVICE_MISMATCH');

  for (const uid of ['', 'has space', 'bad/slash', 'a'.repeat(129), 'ütf8']) {
    const r = await callA({ action: 'session.push', device_id: DEV_A1, sessions: [validSession(uid)] });
    assert.equal(r.status, 400, `expected 400 for session_uid ${uid}`);
    assert.equal(r.body.code, 'INVALID_INPUT');
    const er = await callA({ action: 'session.push', device_id: DEV_A1, events: [validEvent(uid)] });
    assert.equal(er.status, 400, `expected 400 for event session_uid ${uid}`);
  }

  const badNums = [
    validSession('s_1', { latest_task: -1 }),
    validSession('s_1', { sequence: 1.5 }),
    validSession('s_1', { accepted: '1' }),
    validSession('s_1', { compacted: Number.POSITIVE_INFINITY }),
    validSession('s_1', { memory: 123 }),
  ];
  for (const s of badNums) {
    const r = await callA({ action: 'session.push', device_id: DEV_A1, sessions: [s] });
    assert.equal(r.status, 400, JSON.stringify(s));
  }

  for (const badData of [[], 'str', null, 42, undefined]) {
    const r = await callA({ action: 'session.push', device_id: DEV_A1, events: [validEvent('s_1', 1, { task_data: badData })] });
    assert.equal(r.status, 400, `task_data ${String(badData)} should be rejected`);
  }
  const negSeq = await callA({ action: 'session.push', device_id: DEV_A1, events: [validEvent('s_1', -1)] });
  assert.equal(negSeq.status, 400);

  const tooManySessions = await callA({
    action: 'session.push',
    device_id: DEV_A1,
    sessions: Array.from({ length: 51 }, (_, i) => validSession(`s_${i}`)),
  });
  assert.equal(tooManySessions.status, 400);
  const tooManyEvents = await callA({
    action: 'session.push',
    device_id: DEV_A1,
    events: Array.from({ length: 5001 }, (_, i) => validEvent('s_1', i + 1)),
  });
  assert.equal(tooManyEvents.status, 400);

  assert.equal(fake.tables.agent_sessions.length, 0);
  assert.equal(fake.tables.agent_session_events.length, 0);
});

test('session.push upserts sessions, deduplicates events on pull, and session.pull filters origin and advances cursor', async () => {
  const { callA, callB } = setup();

  const p1 = await callA({
    action: 'session.push',
    device_id: DEV_A1,
    sessions: [validSession('s_abc', { sequence: 2 })],
    events: [validEvent('s_abc', 1), validEvent('s_abc', 2)],
  });
  assert.equal(p1.status, 200);
  assert.deepEqual({ ok: p1.body.ok, ps: p1.body.pushed_sessions, pe: p1.body.pushed_events }, { ok: true, ps: 1, pe: 2 });

  // Duplicate retry: events must be ignored, session upsert must merge.
  const p2 = await callA({
    action: 'session.push',
    device_id: DEV_A1,
    sessions: [validSession('s_abc', { sequence: 3, memory: '{"note":"updated"}', updated_at: 1700000100 })],
    events: [validEvent('s_abc', 2), validEvent('s_abc', 3)],
  });
  assert.equal(p2.status, 200);

  // devA2 pushes its own session origin events (same session_uid is a separate seq space per session? unique is (user, session_uid, seq)).
  const p3 = await callA({
    action: 'session.push',
    device_id: DEV_A2,
    sessions: [validSession('s_owned_a2', { origin_device_id: DEV_A2, updated_at: 1700000200 })],
    events: [validEvent('s_other', 1)],
  });
  assert.equal(p3.status, 200);

  // devA2 pulls everything except its own origin_device_id -> only devA1's events.
  const pullA2 = await callA({ action: 'session.pull', device_id: DEV_A2, after_id: 0, limit: 200 });
  assert.equal(pullA2.status, 200);
  const evA2 = pullA2.body.events as { id: number; origin_device_id: string; seq: number }[];
  assert.equal(evA2.length, 3);
  assert.ok(evA2.every((e) => e.origin_device_id === DEV_A1));
  assert.deepEqual(evA2.map((e) => e.seq), [1, 2, 3]);
  assert.equal(pullA2.body.cursor, evA2[evA2.length - 1].id);

  const sessionsA2 = pullA2.body.sessions as { session_uid: string; sequence: number; memory: string }[];
  assert.equal(sessionsA2.length, 1, 'excludes caller origin sessions and upserts instead of duplicating');
  assert.equal(sessionsA2[0].session_uid, 's_abc');
  assert.equal(sessionsA2[0].sequence, 3);
  assert.equal(sessionsA2[0].memory, '{"note":"updated"}');

  // devA1 pulls everything except its own origin -> only devA2's event and devA2's session.
  const pullA1 = await callA({ action: 'session.pull', device_id: DEV_A1 });
  assert.equal(pullA1.body.events.length, 1);
  assert.equal((pullA1.body.events as { origin_device_id: string }[])[0].origin_device_id, DEV_A2);
  assert.deepEqual(
    (pullA1.body.sessions as { session_uid: string }[]).map((s) => s.session_uid),
    ['s_owned_a2'],
  );

  // Pull without device_id filter sees all user events, and cursor advances with after_id.
  const all1 = await callA({ action: 'session.pull', after_id: 0 });
  assert.equal(all1.body.events.length, 4);
  const cursor1 = all1.body.cursor as number;
  const emptyPage = await callA({ action: 'session.pull', after_id: cursor1 });
  assert.equal(emptyPage.status, 200);
  assert.deepEqual(emptyPage.body.events, []);
  assert.equal(emptyPage.body.cursor, cursor1);

  const upd = await callA({
    action: 'session.push',
    device_id: DEV_A1,
    sessions: [validSession('s_abc', { sequence: 4 })],
    events: [validEvent('s_abc', 4)],
  });
  assert.equal(upd.status, 200);
  const afterNew = await callA({ action: 'session.pull', after_id: cursor1 });
  assert.equal((afterNew.body.events as unknown[]).length, 1);
  assert.ok((afterNew.body.cursor as number) > cursor1);
  const sessionsNoFilter = await callA({ action: 'session.pull', device_id: DEV_A2 });
  const abcRow = (sessionsNoFilter.body.sessions as { session_uid: string; sequence: number }[]).find((s) => s.session_uid === 's_abc');
  assert.equal(abcRow?.sequence, 4);

  // Cross-user isolation: user B sees none of A's sessions or events.
  const bPull = await callB({ action: 'session.pull' });
  assert.equal(bPull.status, 200);
  assert.deepEqual(bPull.body.events, []);
  assert.deepEqual(bPull.body.sessions, []);
});

test('session.pull also filters agent_sessions by origin_device_id and session.push chunks events by 500', async () => {
  const { callA, fake } = setup();
  await callA({
    action: 'session.push',
    device_id: DEV_A1,
    sessions: [validSession('s_from_a1', { origin_device_id: DEV_A1, updated_at: 1700000001 })],
  });
  await callA({
    action: 'session.push',
    device_id: DEV_A2,
    sessions: [validSession('s_from_a2', { origin_device_id: DEV_A2, updated_at: 1700000002 })],
  });

  const res = await callA({ action: 'session.pull', device_id: DEV_A1 });
  assert.equal(res.status, 200);
  assert.deepEqual(
    (res.body.sessions as { session_uid: string }[]).map((s) => s.session_uid),
    ['s_from_a2'],
  );

  fake.tables.agent_session_events = [];
  fake.eventBatchSizes = [];
  const events = Array.from({ length: 1100 }, (_, i) => validEvent('s_bulk', i + 1));
  const bulk = await callA({ action: 'session.push', device_id: DEV_A1, sessions: [], events });
  assert.equal(bulk.status, 200);
  assert.equal(bulk.body.pushed_events, 1100);
  assert.deepEqual(fake.eventBatchSizes, [500, 500, 100]);

  const page1 = await callA({ action: 'session.pull', device_id: DEV_A2, after_id: 0, limit: 500 });
  assert.equal((page1.body.events as unknown[]).length, 500);
  const page2 = await callA({ action: 'session.pull', device_id: DEV_A2, after_id: page1.body.cursor, limit: 500 });
  assert.equal((page2.body.events as unknown[]).length, 500);
  const page3 = await callA({ action: 'session.pull', device_id: DEV_A2, after_id: page2.body.cursor, limit: 500 });
  assert.equal((page3.body.events as unknown[]).length, 100);
  assert.equal(new Set([...(page1.body.events as { id: number }[]), ...(page2.body.events as { id: number }[])].map((e) => e.id)).size, 1000);
});

test('STORE_ERROR is returned when PostgREST fails unexpectedly', async () => {
  const fake = new FakeSupabase();
  const failingFetch = (async (input: string | URL | Request, init?: RequestInit) => {
    const url = String(input);
    if (url.includes('/rest/v1/relay_envelopes')) {
      return Response.json({ code: 'XX000', message: 'boom' }, { status: 500 });
    }
    return fake.fetchImpl(input, init);
  }) as typeof fetch;
  const handler = createHttpHandler({
    store: {} as unknown as GroupStore,
    supabaseUrl: BASE_URL,
    serviceKey: SERVICE_KEY,
    fetchImpl: failingFetch,
  });
  const res = await handler(
    new Request('http://localhost/', {
      method: 'POST',
      headers: { Authorization: `Bearer ${userToken(USER_A)}`, 'Content-Type': 'application/json' },
      body: JSON.stringify(pushRelayBody()),
    }),
  );
  assert.equal(res.status, 502);
  const body = (await res.json()) as Record<string, unknown>;
  assert.equal(body.ok, false);
  assert.equal(body.code, 'STORE_ERROR');
});

test('SQL migration defines RLS policies, grants and unique constraints idempotently', () => {
  const here = dirname(fileURLToPath(import.meta.url));
  const sql = readFileSync(join(here, '../../../supabase/migrations/20261229000500_relay_and_session_sync.sql'), 'utf8');
  for (const table of ['relay_envelopes', 'agent_sessions', 'agent_session_events']) {
    assert.ok(sql.includes(`create table if not exists public.${table}`));
    assert.ok(sql.includes(`alter table public.${table} enable row level security`));
    assert.ok(sql.includes(`drop policy if exists ${table}_select_own on public.${table}`));
    assert.ok(sql.includes(`create policy ${table}_select_own on public.${table}`));
  }
  assert.ok(sql.includes('for select to authenticated using (auth.uid() = user_id)'));
  assert.ok(sql.includes('grant select, insert, update, delete on public.relay_envelopes, public.agent_sessions, public.agent_session_events to service_role;'));
  assert.ok(!sql.includes('create policy relay_envelopes_insert'));
});
