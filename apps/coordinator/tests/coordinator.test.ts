import test from 'node:test';
import { userToken, githubUser } from './auth_fixture.ts';
import assert from 'node:assert/strict';
import { CoordinatorService } from '../src/service.ts';
import { createHttpHandler } from '../src/http.ts';
import { MemoryGroupStore } from './memory_store.ts';

const USER_A = 'aaaaaaaa-0000-0000-0000-000000000001';
const USER_B = 'bbbbbbbb-0000-0000-0000-000000000002';

function setup() {
  const store = new MemoryGroupStore();
  let clock = 1700000100;
  const devB = store.seedDevice(USER_A, 'b');
  const devD = store.seedDevice(USER_A, 'd');
  store.seedAgent(USER_A, devB.id, 'researcher');
  store.seedAgent(USER_A, devD.id, 'reviewer');
  const service = new CoordinatorService({ store, now: () => clock, eventId: (() => { let n = 0; return () => `ev-test-${++n}`; })() });
  const advance = (sec: number) => { clock += sec; };
  return { store, service, devB, devD, advance };
}

async function makeGroupAndMembers(s: ReturnType<typeof setup>, groupId = 'g-main') {
  const cg = await s.service.handle(USER_A, { action: 'group.create', group_id: groupId, name: '测试群', command_id: `create-${groupId}` });
  assert.equal(cg.status, 201, JSON.stringify(cg.body));
  const mu = await s.service.handle(USER_A, {
    action: 'group.members.update',
    group_id: groupId,
    add: [
      { agent_id: 'researcher', host_device_id: s.devB.id, duty: 'research' },
      { agent_id: 'reviewer', host_device_id: s.devD.id, duty: 'review' },
    ],
    command_id: `mem-${groupId}`,
  });
  assert.equal(mu.status, 200, JSON.stringify(mu.body));
  assert.equal(mu.body.membership_version, 2);
  return groupId;
}

test('group.create is idempotent by command_id and isolates users', async () => {
  const s = setup();
  await makeGroupAndMembers(s);
  const again = await s.service.handle(USER_A, { action: 'group.create', group_id: 'g-main', name: '别的名字', command_id: 'create-g-main' });
  assert.equal(again.status, 200);
  assert.equal(again.body.deduplicated, true);

  const other = await s.service.handle(USER_B, { action: 'group.sync', group_id: 'g-main' });
  assert.equal(other.status, 404);
  const listB = await s.service.handle(USER_B, { action: 'group.list' });
  assert.deepEqual((listB.body.groups as unknown[]).length, 0);

  const syncA = await s.service.handle(USER_A, { action: 'group.sync', group_id: 'g-main', since_seq: 1 });
  assert.equal(syncA.status, 200);
  const events = syncA.body.events as { seq: number }[];
  assert.ok(events.every((e) => e.seq > 1));
});

test('agent sender identity and membership binding are enforced', async () => {
  const s = setup();
  await makeGroupAndMembers(s);

  const spoofed = await s.service.handle(USER_A, {
    action: 'message.send', group_id: 'g-main', sender_kind: 'agent', agent_id: 'researcher', device_id: s.devD.id, body: { text: 'hi' },
  });
  assert.equal(spoofed.status, 403);

  const okMsg = await s.service.handle(USER_A, {
    action: 'message.send', group_id: 'g-main', sender_kind: 'agent', agent_id: 'researcher', device_id: s.devB.id,
    kind: 'agent.question', body: { text: '周四还是周五？', to: 'reviewer' }, command_id: 'q-1',
  });
  assert.equal(okMsg.status, 200, JSON.stringify(okMsg.body));
  const evt = okMsg.body.event as { sender_id: string; sender_kind: string };
  assert.equal(evt.sender_id, 'researcher');
  assert.equal(evt.sender_kind, 'agent');

  const badKind = await s.service.handle(USER_A, {
    action: 'message.send', group_id: 'g-main', kind: 'task.cancelled', body: { text: 'forged' },
  });
  assert.equal(badKind.status, 400);

  const badReply = await s.service.handle(USER_A, {
    action: 'message.send', group_id: 'g-main', body: { text: 'reply' }, reply_to: 'evt-missing',
  });
  assert.equal(badReply.status, 404);

  const unregisteredAgent = await s.service.handle(USER_A, {
    action: 'group.members.update', group_id: 'g-main', add: [{ agent_id: 'ghost', host_device_id: s.devB.id }],
  });
  assert.equal(unregisteredAgent.status, 200);
  const ghostMsg = await s.service.handle(USER_A, {
    action: 'message.send', group_id: 'g-main', sender_kind: 'agent', agent_id: 'ghost', device_id: s.devB.id, body: { text: 'x' },
  });
  assert.equal(ghostMsg.status, 403);
  assert.equal((ghostMsg.body as { code?: string }).code, 'AGENT_NOT_ON_DEVICE');
});

test('full cross-device task lifecycle: claim, lease, deps, artifact review', async () => {
  const s = setup();
  await makeGroupAndMembers(s);

  const create = await s.service.handle(USER_A, {
    action: 'task.create', group_id: 'g-main', task_id: 't-1', goal: '写周报', acceptance: '中文输出',
    steps: [
      { step_id: 's-research', assignee_agent_id: 'researcher' },
      { step_id: 's-review', assignee_agent_id: 'reviewer', depends_on: ['s-research'] },
    ],
    command_id: 'create-task-1',
  });
  assert.equal(create.status, 200, JSON.stringify(create.body));

  const cycle = await s.service.handle(USER_A, {
    action: 'task.create', group_id: 'g-main', task_id: 't-bad', goal: 'bad',
    steps: [
      { step_id: 'a', assignee_agent_id: 'researcher', depends_on: ['b'] },
      { step_id: 'b', assignee_agent_id: 'researcher', depends_on: ['a'] },
    ],
  });
  assert.equal(cycle.status, 400);
  assert.equal((cycle.body as { code?: string }).code, 'INVALID_STEP_GRAPH');

  const earlyDep = await s.service.handle(USER_A, {
    action: 'task.claim', group_id: 'g-main', task_id: 't-1', step_id: 's-review', device_id: s.devD.id, agent_id: 'reviewer',
  });
  assert.equal(earlyDep.status, 409);
  assert.equal((earlyDep.body as { code?: string }).code, 'DEPENDENCIES_NOT_MET');

  const wrongAgent = await s.service.handle(USER_A, {
    action: 'task.claim', group_id: 'g-main', task_id: 't-1', step_id: 's-research', device_id: s.devD.id, agent_id: 'reviewer',
  });
  assert.equal(wrongAgent.status, 409);

  const claim1 = await s.service.handle(USER_A, {
    action: 'task.claim', group_id: 'g-main', task_id: 't-1', device_id: s.devB.id, agent_id: 'researcher', lease_seconds: 60, command_id: 'claim-b-1',
  });
  assert.equal(claim1.status, 200, JSON.stringify(claim1.body));
  assert.equal((claim1.body.event as { kind: string }).kind, 'step.assign');
  assert.equal((claim1.body.task as { status: string }).status, 'running');
  const firstLease = (claim1.body as { task: { lease_expires_at: number; revision: number } }).task.lease_expires_at;

  s.advance(30);
  const hb = await s.service.handle(USER_A, {
    action: 'task.heartbeat', group_id: 'g-main', task_id: 't-1', device_id: s.devB.id, epoch: 1, lease_seconds: 60,
  });
  assert.equal(hb.status, 200);
  assert.ok((hb.body.task as { lease_expires_at: number }).lease_expires_at > firstLease);
  assert.equal((hb.body.task as { revision: number }).revision, (claim1.body.task as { revision: number }).revision);

  const sub1 = await s.service.handle(USER_A, {
    action: 'step.submit', group_id: 'g-main', task_id: 't-1', step_id: 's-research', epoch: 1,
    device_id: s.devB.id, agent_id: 'researcher', result: { notes: '初稿资料' },
    artifact: { artifact_id: 'draft', title: '草稿', content_hash: 'c'.repeat(64) }, command_id: 'sub-1',
  });
  assert.equal(sub1.status, 200, JSON.stringify(sub1.body));
  assert.equal((sub1.body.task as { status: string }).status, 'running');
  assert.equal((sub1.body.artifact as { version: number }).version, 1);

  const claim2 = await s.service.handle(USER_A, {
    action: 'task.claim', group_id: 'g-main', task_id: 't-1', step_id: 's-review', device_id: s.devD.id, agent_id: 'reviewer',
  });
  assert.equal(claim2.status, 200, JSON.stringify(claim2.body));

  const sub2 = await s.service.handle(USER_A, {
    action: 'step.submit', group_id: 'g-main', task_id: 't-1', step_id: 's-review', epoch: 1,
    device_id: s.devD.id, agent_id: 'reviewer', result: { notes: '审校通过' },
    artifact: { artifact_id: 'draft', title: '定稿' }, command_id: 'sub-2',
  });
  assert.equal(sub2.status, 200, JSON.stringify(sub2.body));
  assert.equal((sub2.body.task as { status: string }).status, 'awaiting_review');
  assert.equal((sub2.body.artifact as { version: number }).version, 2);

  const wrongVer = await s.service.handle(USER_A, {
    action: 'task.review', group_id: 'g-main', task_id: 't-1', decision: 'accept', artifact_version: 1,
  });
  assert.equal(wrongVer.status, 409);
  assert.equal((wrongVer.body as { code?: string }).code, 'ARTIFACT_VERSION_CONFLICT');

  const accept = await s.service.handle(USER_A, {
    action: 'task.review', group_id: 'g-main', task_id: 't-1', decision: 'accept', artifact_version: 2, command_id: 'accept-1',
  });
  assert.equal(accept.status, 200, JSON.stringify(accept.body));
  assert.equal((accept.body.task as { status: string }).status, 'completed');
  assert.equal((accept.body.artifact as { status: string }).status, 'accepted');
});

test('cancel bumps epoch and late results are recorded as body-less audit only', async () => {
  const s = setup();
  await makeGroupAndMembers(s);
  await s.service.handle(USER_A, { action: 'task.create', group_id: 'g-main', task_id: 't-c', goal: 'cancel test' });
  await s.service.handle(USER_A, {
    action: 'task.claim', group_id: 'g-main', task_id: 't-c', device_id: s.devB.id, agent_id: 'researcher',
  });

  const cancel = await s.service.handle(USER_A, { action: 'task.cancel', group_id: 'g-main', task_id: 't-c', command_id: 'cancel-1' });
  assert.equal(cancel.status, 200);
  assert.equal((cancel.body.task as { status: string; epoch: number }).status, 'cancelled');
  assert.equal((cancel.body.task as { epoch: number }).epoch, 2);

  const late = await s.service.handle(USER_A, {
    action: 'step.submit', group_id: 'g-main', task_id: 't-c', step_id: 's-any', epoch: 1,
    device_id: s.devB.id, agent_id: 'researcher', result: { secret: '机密正文不应入库' },
  });
  assert.equal(late.status, 200);
  assert.equal(late.body.accepted, false);
  assert.equal(late.body.stale, true);

  const sync = await s.service.handle(USER_A, { action: 'group.sync', group_id: 'g-main' });
  const events = sync.body.events as { kind: string; body: Record<string, unknown> }[];
  const audit = events.find((e) => e.kind === 'audit.stale_result_dropped');
  assert.ok(audit);
  assert.equal(JSON.stringify(audit.body).includes('机密正文不应入库'), false);
});

test('command_id dedup survives lease refresh and rejects conflicting reuse', async () => {
  const s = setup();
  await makeGroupAndMembers(s);
  await s.service.handle(USER_A, { action: 'task.create', group_id: 'g-main', task_id: 't-d', goal: 'dedup' });

  const c1 = await s.service.handle(USER_A, {
    action: 'task.claim', group_id: 'g-main', task_id: 't-d', device_id: s.devB.id, agent_id: 'researcher', command_id: 'cmd-claim-d',
  });
  assert.equal(c1.status, 200);
  s.advance(40);
  const retry = await s.service.handle(USER_A, {
    action: 'task.claim', group_id: 'g-main', task_id: 't-d', device_id: s.devB.id, agent_id: 'researcher', command_id: 'cmd-claim-d',
  });
  assert.equal(retry.status, 200);
  assert.equal(retry.body.deduplicated, true);
  assert.equal((retry.body.event as { seq: number }).seq, (c1.body.event as { seq: number }).seq);

  const conflict = await s.service.handle(USER_A, {
    action: 'task.claim', group_id: 'g-main', task_id: 't-d', device_id: s.devB.id, agent_id: 'researcher', step_id: 'other', command_id: 'cmd-claim-d',
  });
  assert.equal(conflict.status, 409);

  const concurrent = await Promise.all([
    s.service.handle(USER_A, { action: 'task.create', group_id: 'g-main', task_id: 't-conc', goal: 'g1', command_id: 'conc-1' }),
    s.service.handle(USER_A, { action: 'task.create', group_id: 'g-main', task_id: 't-conc', goal: 'g1', command_id: 'conc-1' }),
  ]);
  assert.ok(concurrent.every((r) => r.status === 200), JSON.stringify(concurrent.map((r) => r.body)));
});

test('lease expiry sweep requeues task, bumps epoch and fences old holder', async () => {
  const s = setup();
  await makeGroupAndMembers(s);
  const forbidden = await s.service.handle(USER_A, { action: 'sweep' }, false);
  assert.equal(forbidden.status, 403);

  await s.service.handle(USER_A, {
    action: 'task.create', group_id: 'g-main', task_id: 't-s', goal: 'sweep me',
    steps: [{ step_id: 'only', assignee_agent_id: 'researcher' }],
  });
  const claimed = await s.service.handle(USER_A, {
    action: 'task.claim', group_id: 'g-main', task_id: 't-s', device_id: s.devB.id, agent_id: 'researcher', lease_seconds: 15,
  });
  assert.equal(claimed.status, 200, JSON.stringify(claimed.body));
  s.store.tasks.find((t) => t.task_id === 't-s')!.lease_expires_at = 1;

  const swept = await s.service.handle(USER_A, { action: 'sweep', limit: 10 }, true);
  assert.equal(swept.status, 200);
  const requeued = (swept.body.requeued as { task: { status: string; epoch: number } }[]);
  assert.equal(requeued.length, 1);
  assert.equal(requeued[0].task.status, 'queued');
  assert.equal(requeued[0].task.epoch, 2);

  const oldHb = await s.service.handle(USER_A, {
    action: 'task.heartbeat', group_id: 'g-main', task_id: 't-s', device_id: s.devB.id, epoch: 1,
  });
  assert.equal(oldHb.status, 409);
  assert.equal((oldHb.body as { code?: string }).code, 'STALE_EPOCH');
});

test('removing member pauses their active tasks and bumps membership_version', async () => {
  const s = setup();
  await makeGroupAndMembers(s);
  await s.service.handle(USER_A, {
    action: 'task.create', group_id: 'g-main', task_id: 't-m', goal: 'member change',
    assignee_agent_id: 'researcher', steps: [{ step_id: 'p1', assignee_agent_id: 'researcher' }],
  });
  await s.service.handle(USER_A, {
    action: 'task.claim', group_id: 'g-main', task_id: 't-m', device_id: s.devB.id, agent_id: 'researcher',
  });
  const rm = await s.service.handle(USER_A, {
    action: 'group.members.update', group_id: 'g-main', remove: ['researcher'],
  });
  assert.equal(rm.status, 200, JSON.stringify(rm.body));
  assert.equal(rm.body.membership_version, 3);
  const task = s.store.tasks.find((t) => t.task_id === 't-m')!;
  assert.equal(task.status, 'paused');

  const msg = await s.service.handle(USER_A, {
    action: 'message.send', group_id: 'g-main', sender_kind: 'agent', agent_id: 'researcher', device_id: s.devB.id, body: { text: 'still here?' },
  });
  assert.equal(msg.status, 403);
});

test('HTTP handler enforces JWT via Supabase Auth and serves health/CORS', async () => {
  const s = setup();
  const seenTokens: string[] = [];
  const fakeFetch: typeof fetch = async (input, init) => {
    const url = String(input);
    if (url.endsWith('/rpc/onagents_github_session')) return Response.json(true);
    if (url.endsWith('/auth/v1/user')) {
      const headers = new Headers(init?.headers);
      seenTokens.push(headers.get('Authorization') ?? '');
      if (headers.get('Authorization') === `Bearer ${userToken(USER_A)}`) {
        return new Response(JSON.stringify(githubUser(USER_A)), { status: 200 });
      }
      return new Response('{"msg":"invalid"}', { status: 401 });
    }
    throw new Error(`unexpected fetch ${url}`);
  };

  const handler = createHttpHandler({
    store: s.store,
    supabaseUrl: 'http://local.test:54321',
    serviceKey: 'sb_secret_test',
    fetchImpl: fakeFetch,
  });

  const opt = await handler(new Request('http://local/functions/v1/coordinator', { method: 'OPTIONS' }));
  assert.equal(opt.status, 204);
  const health = await handler(new Request('http://local/functions/v1/coordinator/health'));
  assert.equal(health.status, 200);
  const status = await health.json();
  assert.match(status.build, /^[0-9a-f]{64}$/);
  assert.deepEqual(status, { ok: true, service: 'onagents-coordinator', build: status.build });

  const noAuth = await handler(new Request('http://local/functions/v1/coordinator', { method: 'POST', body: '{"action":"group.list"}' }));
  assert.equal(noAuth.status, 401);

  const badAuth = await handler(new Request('http://local/functions/v1/coordinator', {
    method: 'POST', headers: { Authorization: 'Bearer bad' }, body: '{"action":"group.list"}',
  }));
  assert.equal(badAuth.status, 401);

  const good = await handler(new Request('http://local/functions/v1/coordinator', {
    method: 'POST', headers: { Authorization: `Bearer ${userToken(USER_A)}` }, body: '{"action":"group.create","group_id":"hg1","name":"HTTP群"}',
  }));
  assert.equal(good.status, 201, await good.text());
  assert.deepEqual(seenTokens, ['Bearer bad', `Bearer ${userToken(USER_A)}`]);
});

test('net.whoami reports caller public IP from x-forwarded-for and requires auth', async () => {
  const s = setup();
  const fakeFetch: typeof fetch = async (input, init) => {
    const url = String(input);
    if (url.endsWith('/rpc/onagents_github_session')) return Response.json(true);
    if (url.endsWith('/auth/v1/user')) {
      const headers = new Headers(init?.headers);
      if (headers.get('Authorization') === `Bearer ${userToken(USER_A)}`) {
        return new Response(JSON.stringify(githubUser(USER_A)), { status: 200 });
      }
      return new Response('{"msg":"invalid"}', { status: 401 });
    }
    throw new Error(`unexpected fetch ${url}`);
  };
  const handler = createHttpHandler({
    store: s.store,
    supabaseUrl: 'http://local.test:54321',
    serviceKey: 'sb_secret_test',
    fetchImpl: fakeFetch,
  });

  const ok = await handler(new Request('http://local/functions/v1/coordinator', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${userToken(USER_A)}`,
      'x-forwarded-for': '117.143.105.63, 10.0.0.1',
    },
    body: '{"action":"net.whoami"}',
  }));
  assert.equal(ok.status, 200);
  const body = await ok.json() as { ok: boolean; public_ip: string; server_time: number };
  assert.equal(body.ok, true);
  assert.equal(body.public_ip, '117.143.105.63');
  assert.ok(Number.isInteger(body.server_time));

  const ipv6 = await handler(new Request('http://local/functions/v1/coordinator', {
    method: 'POST',
    headers: { Authorization: `Bearer ${userToken(USER_A)}`, 'x-forwarded-for': '2001:db8::1, 10.0.0.2' },
    body: '{"action":"net.whoami"}',
  }));
  assert.equal((await ipv6.json() as { public_ip: string }).public_ip, '2001:db8::1');

  const garbage = await handler(new Request('http://local/functions/v1/coordinator', {
    method: 'POST',
    headers: { Authorization: `Bearer ${userToken(USER_A)}`, 'x-forwarded-for': '999.1.1.1' },
    body: '{"action":"net.whoami"}',
  }));
  assert.equal((await garbage.json() as { public_ip: string }).public_ip, '');

  const unauthorized = await handler(new Request('http://local/functions/v1/coordinator', {
    method: 'POST',
    body: '{"action":"net.whoami"}',
  }));
  assert.equal(unauthorized.status, 401);
});
