import test from 'node:test';
import assert from 'node:assert/strict';
import { CoordinatorService } from '../src/service.ts';
import { HttpGroupStore } from '../src/store.ts';
import type { CommitRequest } from '../src/types.ts';
import { MemoryGroupStore } from './memory_store.ts';

const USER_A = 'aaaaaaaa-0000-0000-0000-000000000001';

function setup() {
  const store = new MemoryGroupStore();
  let clock = Math.floor(Date.now() / 1000);
  const devB = store.seedDevice(USER_A, 'b');
  const devD = store.seedDevice(USER_A, 'd');
  store.seedAgent(USER_A, devB.id, 'researcher');
  store.seedAgent(USER_A, devD.id, 'reviewer');
  const service = new CoordinatorService({
    store,
    now: () => clock,
    eventId: (() => { let n = 0; return () => `ev-lh-${++n}-${Math.random().toString(36).slice(2)}`; })(),
  });
  const advance = (sec: number) => { clock += sec; };
  return { store, service, devB, devD, advance, now: () => clock };
}

async function makeGroup(s: ReturnType<typeof setup>) {
  const cg = await s.service.handle(USER_A, { action: 'group.create', group_id: 'g-lh', name: '硬化测试' });
  assert.equal(cg.status, 201, JSON.stringify(cg.body));
  const mu = await s.service.handle(USER_A, {
    action: 'group.members.update',
    group_id: 'g-lh',
    add: [
      { agent_id: 'researcher', host_device_id: s.devB.id },
      { agent_id: 'reviewer', host_device_id: s.devD.id },
    ],
  });
  assert.equal(mu.status, 200, JSON.stringify(mu.body));
}

async function createTask(s: ReturnType<typeof setup>, taskId: string, extra: Record<string, unknown> = {}) {
  const r = await s.service.handle(USER_A, {
    action: 'task.create',
    group_id: 'g-lh',
    task_id: taskId,
    goal: `goal ${taskId}`,
    steps: [
      { step_id: 'sa', assignee_agent_id: 'researcher' },
      { step_id: 'sb', assignee_agent_id: 'reviewer' },
    ],
    ...extra,
  });
  assert.equal(r.status, 200, JSON.stringify(r.body));
}

async function claimStep(s: ReturnType<typeof setup>, taskId: string, stepId: string, deviceId: string, agentId: string, leaseSeconds = 60) {
  const r = await s.service.handle(USER_A, {
    action: 'task.claim', group_id: 'g-lh', task_id: taskId, step_id: stepId,
    device_id: deviceId, agent_id: agentId, lease_seconds: leaseSeconds,
  });
  assert.equal(r.status, 200, JSON.stringify(r.body));
  return r;
}

test('independent expired step lease sweep resets only the expired step with attempt+1 and fences old attempt', async () => {
  const s = setup();
  await makeGroup(s);
  await createTask(s, 't-step-sweep');
  await claimStep(s, 't-step-sweep', 'sa', s.devB.id, 'researcher', 60);
  await claimStep(s, 't-step-sweep', 'sb', s.devD.id, 'reviewer', 300);

  const nowWall = s.now();
  const taskRow = s.store.tasks.find((t) => t.task_id === 't-step-sweep')!;
  assert.equal(taskRow.epoch, 1);
  taskRow.lease_expires_at = nowWall + 3600;
  const sa = s.store.steps.find((x) => x.task_id === 't-step-sweep' && x.step_id === 'sa')!;
  const sb = s.store.steps.find((x) => x.task_id === 't-step-sweep' && x.step_id === 'sb')!;
  sa.lease_expires_at = nowWall - 5;
  const sbLease = sb.lease_expires_at;

  const swept = await s.service.handle(USER_A, { action: 'sweep', limit: 100 }, true);
  assert.equal(swept.status, 200, JSON.stringify(swept.body));
  assert.equal((swept.body.requeued as unknown[]).length, 0);
  assert.equal((swept.body.step_leases_reset as unknown[]).length, 1);

  assert.equal(taskRow.status, 'running');
  assert.equal(taskRow.epoch, 1, 'task epoch must not bump on step-only lease expiry');
  assert.equal(sa.status, 'pending');
  assert.equal(sa.attempt, 2);
  assert.equal(sa.claimed_by_device_id, null);
  assert.equal(sa.lease_expires_at, null);
  assert.equal(sb.status, 'running');
  assert.equal(sb.attempt, 1);
  assert.equal(sb.lease_expires_at, sbLease);
  assert.equal(sb.claimed_by_device_id, s.devD.id);
  assert.ok(s.store.events.some((e) => e.kind === 'task.step_lease_expired' && e.seq === s.store.groups[0].last_seq));

  const lateOldAttempt = await s.service.handle(USER_A, {
    action: 'step.submit', group_id: 'g-lh', task_id: 't-step-sweep', step_id: 'sa',
    attempt: 1, epoch: 1, device_id: s.devB.id, agent_id: 'researcher', result: { stale: true },
  });
  assert.equal(lateOldAttempt.status, 404);
  assert.equal(lateOldAttempt.body.code, 'STEP_NOT_FOUND');

  const reclaim = await s.service.handle(USER_A, {
    action: 'task.claim', group_id: 'g-lh', task_id: 't-step-sweep', step_id: 'sa',
    device_id: s.devB.id, agent_id: 'researcher', lease_seconds: 120,
  });
  assert.equal(reclaim.status, 200, JSON.stringify(reclaim.body));
  assert.equal(sa.status, 'running');
  assert.equal(sa.attempt, 2);

  const submitNew = await s.service.handle(USER_A, {
    action: 'step.submit', group_id: 'g-lh', task_id: 't-step-sweep', step_id: 'sa',
    attempt: 2, epoch: 1, device_id: s.devB.id, agent_id: 'researcher', result: { ok: true },
  });
  assert.equal(submitNew.status, 200, JSON.stringify(submitNew.body));
});

test('step.submit rejects expired step lease and expired task lease with 409 LEASE_EXPIRED', async () => {
  const s = setup();
  await makeGroup(s);
  await createTask(s, 't-exp');
  await claimStep(s, 't-exp', 'sa', s.devB.id, 'researcher', 60);

  s.advance(61);
  const expiredStep = await s.service.handle(USER_A, {
    action: 'step.submit', group_id: 'g-lh', task_id: 't-exp', step_id: 'sa', epoch: 1,
    device_id: s.devB.id, agent_id: 'researcher', result: { late: 1 },
  });
  assert.equal(expiredStep.status, 409);
  assert.equal(expiredStep.body.code, 'LEASE_EXPIRED');

  const taskRow = s.store.tasks.find((t) => t.task_id === 't-exp')!;
  const stepRow = s.store.steps.find((x) => x.step_id === 'sa')!;
  stepRow.lease_expires_at = s.now() + 300;
  taskRow.lease_expires_at = s.now() - 1;
  const expiredTask = await s.service.handle(USER_A, {
    action: 'step.submit', group_id: 'g-lh', task_id: 't-exp', step_id: 'sa', epoch: 1,
    device_id: s.devB.id, agent_id: 'researcher', result: { late: 2 },
  });
  assert.equal(expiredTask.status, 409);
  assert.equal(expiredTask.body.code, 'LEASE_EXPIRED');
});

test('removed member and paused task step heartbeats are rejected and never extend leases', async () => {
  const s = setup();
  await makeGroup(s);
  await createTask(s, 't-hb');
  await claimStep(s, 't-hb', 'sa', s.devB.id, 'researcher', 60);

  const rm = await s.service.handle(USER_A, { action: 'group.members.update', group_id: 'g-lh', remove: ['researcher'] });
  assert.equal(rm.status, 200, JSON.stringify(rm.body));

  const saAfterRm = s.store.steps.find((x) => x.task_id === 't-hb' && x.step_id === 'sa')!;
  assert.equal(saAfterRm.status, 'pending');
  assert.equal(saAfterRm.claimed_by_device_id, null);
  assert.equal(saAfterRm.lease_expires_at, null);

  for (const withAgent of [false, true]) {
    saAfterRm.status = 'running';
    saAfterRm.claimed_by_device_id = s.devB.id;
    saAfterRm.lease_expires_at = s.now() + 30;
    const hb = await s.service.handle(USER_A, {
      action: 'task.heartbeat', group_id: 'g-lh', task_id: 't-hb', step_id: 'sa', epoch: 1,
      device_id: s.devB.id, lease_seconds: 300, ...(withAgent ? { agent_id: 'researcher' } : {}),
    });
    assert.ok(hb.status === 403 || hb.status === 409, JSON.stringify(hb.body));
    assert.equal(saAfterRm.lease_expires_at, s.now() + 30, 'removed member must not extend step lease');
  }

  await s.service.handle(USER_A, { action: 'group.members.update', group_id: 'g-lh', add: [{ agent_id: 'researcher', host_device_id: s.devB.id }] });
  await createTask(s, 't-pause', { steps: [{ step_id: 'only', assignee_agent_id: 'reviewer' }] });
  await claimStep(s, 't-pause', 'only', s.devD.id, 'reviewer', 120);
  const paused = await s.service.handle(USER_A, { action: 'task.pause', group_id: 'g-lh', task_id: 't-pause' });
  assert.equal(paused.status, 200, JSON.stringify(paused.body));
  const pStep = s.store.steps.find((x) => x.task_id === 't-pause' && x.step_id === 'only')!;
  assert.equal(pStep.status, 'pending');
  assert.equal(pStep.claimed_by_device_id, null);
  assert.equal(pStep.lease_expires_at, null);

  const pausedHb = await s.service.handle(USER_A, {
    action: 'task.heartbeat', group_id: 'g-lh', task_id: 't-pause', step_id: 'only', epoch: 1,
    device_id: s.devD.id, agent_id: 'reviewer', lease_seconds: 300,
  });
  assert.equal(pausedHb.status, 409);

  const tPauseRow = s.store.tasks.find((t) => t.task_id === 't-pause')!;
  pStep.status = 'running';
  pStep.claimed_by_device_id = s.devD.id;
  pStep.lease_expires_at = s.now() + 30;
  const pausedStillRunningStepHb = await s.service.handle(USER_A, {
    action: 'task.heartbeat', group_id: 'g-lh', task_id: 't-pause', step_id: 'only', epoch: 1,
    device_id: s.devD.id, agent_id: 'reviewer', lease_seconds: 300,
  });
  assert.equal(pausedStillRunningStepHb.status, 409);
  assert.equal(pausedStillRunningStepHb.body.code, 'LEASE_LOST');
  assert.equal(pStep.lease_expires_at, s.now() + 30);
  assert.equal(tPauseRow.status, 'paused');
});

test('heartbeat never extends an expired step lease and task-level heartbeat extends live held running steps', async () => {
  const s = setup();
  await makeGroup(s);
  await createTask(s, 't-beat');
  await claimStep(s, 't-beat', 'sa', s.devB.id, 'researcher', 60);
  const sa = s.store.steps.find((x) => x.task_id === 't-beat' && x.step_id === 'sa')!;

  s.advance(61);
  const oldLease = sa.lease_expires_at;
  const expiredHb = await s.service.handle(USER_A, {
    action: 'task.heartbeat', group_id: 'g-lh', task_id: 't-beat', step_id: 'sa', epoch: 1,
    device_id: s.devB.id, lease_seconds: 300,
  });
  assert.equal(expiredHb.status, 409);
  assert.equal(expiredHb.body.code, 'LEASE_LOST');
  assert.equal(sa.lease_expires_at, oldLease);

  const taskLease = s.store.tasks.find((t) => t.task_id === 't-beat')!.lease_expires_at;
  await s.service.handle(USER_A, { action: 'task.heartbeat', group_id: 'g-lh', task_id: 't-beat', epoch: 1, device_id: s.devB.id, lease_seconds: 300 });
  assert.equal(sa.lease_expires_at, oldLease, 'task-level heartbeat must not revive an expired step lease');
  assert.ok(s.store.tasks.find((t) => t.task_id === 't-beat')!.lease_expires_at! > taskLease!);

  sa.lease_expires_at = s.now() + 20;
  const liveBeat = await s.service.handle(USER_A, {
    action: 'task.heartbeat', group_id: 'g-lh', task_id: 't-beat', epoch: 1, device_id: s.devB.id, lease_seconds: 200,
  });
  assert.equal(liveBeat.status, 200, JSON.stringify(liveBeat.body));
  assert.ok(sa.lease_expires_at > s.now() + 100, 'task-level heartbeat extends held live running step lease');
});

test('task.review and group.members.update reject command_id reuse with different content', async () => {
  const s = setup();
  await makeGroup(s);
  await createTask(s, 't-rev', { steps: [{ step_id: 'only', assignee_agent_id: 'researcher' }] });
  await claimStep(s, 't-rev', 'only', s.devB.id, 'researcher');
  const sub = await s.service.handle(USER_A, {
    action: 'step.submit', group_id: 'g-lh', task_id: 't-rev', step_id: 'only', epoch: 1,
    device_id: s.devB.id, agent_id: 'researcher', result: { done: true },
  });
  assert.equal(sub.status, 200);

  const r1 = await s.service.handle(USER_A, {
    action: 'task.review', group_id: 'g-lh', task_id: 't-rev', decision: 'accept', command_id: 'cmd-review-x',
  });
  assert.equal(r1.status, 200, JSON.stringify(r1.body));
  const r2 = await s.service.handle(USER_A, {
    action: 'task.review', group_id: 'g-lh', task_id: 't-rev', decision: 'request_changes', command_id: 'cmd-review-x',
  });
  assert.equal(r2.status, 409);
  assert.equal(r2.body.code, 'COMMAND_CONFLICT');
  const r1Dup = await s.service.handle(USER_A, {
    action: 'task.review', group_id: 'g-lh', task_id: 't-rev', decision: 'accept', command_id: 'cmd-review-x',
  });
  assert.equal(r1Dup.status, 200);
  assert.equal(r1Dup.body.deduplicated, true);

  const m1 = await s.service.handle(USER_A, {
    action: 'group.members.update', group_id: 'g-lh', remove: ['reviewer'], command_id: 'cmd-mem-x',
  });
  assert.equal(m1.status, 200);
  const m2 = await s.service.handle(USER_A, {
    action: 'group.members.update', group_id: 'g-lh', remove: ['researcher'], command_id: 'cmd-mem-x',
  });
  assert.equal(m2.status, 409);
  assert.equal(m2.body.code, 'COMMAND_CONFLICT');
  const m1Dup = await s.service.handle(USER_A, {
    action: 'group.members.update', group_id: 'g-lh', remove: ['reviewer'], command_id: 'cmd-mem-x',
  });
  assert.equal(m1Dup.status, 200);
  assert.equal(m1Dup.body.deduplicated, true);
});

test('service retries transient STEP_CONFLICT with fresh snapshot', async () => {
  const s = setup();
  await makeGroup(s);
  await createTask(s, 't-retry');
  const origCommit = s.store.commit.bind(s.store);
  let injected = 0;
  s.store.commit = async (req: CommitRequest) => {
    if (injected < 2 && req.step_ops?.some((o) => o.op === 'update')) {
      injected += 1;
      return { ok: false, code: 'STEP_CONFLICT' };
    }
    return origCommit(req);
  };
  const claim = await s.service.handle(USER_A, {
    action: 'task.claim', group_id: 'g-lh', task_id: 't-retry', device_id: s.devB.id, agent_id: 'researcher', command_id: 'cmd-retry-step',
  });
  assert.equal(claim.status, 200, JSON.stringify(claim.body));
  assert.equal(injected, 2);

  await createTask(s, 't-retry2', { steps: [{ step_id: 'only2', assignee_agent_id: 'researcher' }] });
  s.store.commit = async () => ({ ok: false, code: 'STEP_CONFLICT' });
  const exhausted = await s.service.handle(USER_A, {
    action: 'task.claim', group_id: 'g-lh', task_id: 't-retry2', device_id: s.devB.id, agent_id: 'researcher',
  });
  assert.equal(exhausted.status, 409);
  assert.equal(exhausted.body.code, 'CONTENTION_RETRY_EXHAUSTED');
});

test('HttpGroupStore paginates tasks, steps and artifacts beyond 1000 rows with deterministic order', async () => {
  const tasks = Array.from({ length: 2350 }, (_, i) => ({ task_id: `t-${i}` }));
  const steps = Array.from({ length: 2305 }, (_, i) => ({ step_id: `s-${i}` }));
  const artifacts = Array.from({ length: 1100 }, (_, i) => ({ artifact_id: `a-${i}` }));
  const calls: { path: string; limit: number; offset: number; order: string | null }[] = [];

  const fakeFetch: typeof fetch = async (input) => {
    const u = new URL(String(input));
    const limit = Number(u.searchParams.get('limit'));
    const offset = Number(u.searchParams.get('offset'));
    const path = u.pathname;
    const order = u.searchParams.get('order');
    calls.push({ path, limit, offset, order });
    const source = path.endsWith('/tasks') ? tasks : path.endsWith('/task_steps') ? steps : artifacts;
    return new Response(JSON.stringify(source.slice(offset, offset + limit)), {
      status: 200,
      headers: { 'content-type': 'application/json' },
    });
  };

  const store = new HttpGroupStore({ supabaseUrl: 'https://example.test', serviceKey: 'key', fetchImpl: fakeFetch });
  const gotTasks = await store.listTasks(USER_A, 'g-lh');
  const gotSteps = await store.listSteps(USER_A, 'g-lh');
  const gotArts = await store.listArtifacts(USER_A, 'g-lh');

  assert.equal(gotTasks.length, 2350);
  assert.equal(gotSteps.length, 2305);
  assert.equal(gotArts.length, 1100);
  for (const c of calls) {
    assert.equal(c.limit, 1000);
    assert.match(c.order ?? '', /,/);
  }
  const stepCalls = calls.filter((c) => c.path.endsWith('/task_steps'));
  assert.deepEqual(stepCalls.map((c) => c.offset), [0, 1000, 2000]);
});
