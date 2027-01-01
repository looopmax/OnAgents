import test from 'node:test';
import assert from 'node:assert/strict';
import { createHttpHandler } from '../src/http.ts';
import { githubUser, userToken } from './auth_fixture.ts';
import { MemoryGroupStore } from './memory_store.ts';

const alice = 'aaaaaaaa-0000-0000-0000-000000000001';

async function request(token: string, user: unknown, action = 'net.whoami', status = 200, active = true) {
  let calls = 0;
  const fakeAuth: typeof fetch = async (input, init) => {
    if (String(input).endsWith('/rpc/onagents_github_session')) {
      assert.equal(new Headers(init?.headers).get('authorization'), `Bearer ${token}`);
      assert.equal(init?.method,'POST');
      return Response.json(active);
    }
    calls += 1;
    assert.equal(String(input), 'https://auth.test/auth/v1/user');
    assert.equal(init?.redirect, 'error');
    assert.equal(new Headers(init?.headers).get('authorization'), `Bearer ${token}`);
    return Response.json(user, { status });
  };
  const handle = createHttpHandler({
    store: new MemoryGroupStore(), supabaseUrl: 'https://auth.test',
    serviceKey: 'server-only', fetchImpl: fakeAuth,
  });
  const result = await handle(new Request('https://auth.test/coordinator', {
    method: 'POST', headers: { Authorization: `Bearer ${token}` },
    body: JSON.stringify({ action, user_id: alice, provider: 'github' }),
  }));
  assert.equal(calls, 1);
  return result;
}

test('only the Supabase-verified token may identify the caller', async () => {
  assert.equal((await request(userToken(alice), githubUser(alice), 'net.whoami', 401)).status, 401);
  assert.equal((await request(userToken('other'), githubUser(alice))).status, 403);
  assert.equal((await request('broken', githubUser(alice))).status, 403);
  assert.equal((await request('test.e30.test', githubUser(alice))).status, 403);
  assert.equal((await request(userToken(alice), { id: alice, user_metadata: { provider: 'github' } })).status, 403);
});

test('Unconfirmed GitHub-linked email sign-in does not authorize any coordinator data route', async () => {
  const user = { id: alice, app_metadata: { provider: 'email', providers: ['email', 'github'] } };
  const token = userToken(alice, { app_metadata: user.app_metadata, amr: [{ method: 'password' }] });
  for (const action of ['net.whoami', 'group.list', 'relay.pull', 'relay.push', 'session.pull', 'session.push']) {
    const response = await request(token, user, action);
    assert.equal(response.status, 403);
    assert.equal((await response.json()).code, 'GITHUB_REQUIRED');
  }
  const oauth = userToken(alice, { app_metadata: user.app_metadata, amr: [{ method: 'oauth' }, { method: 'totp' }] });
  assert.equal((await request(oauth, user)).status, 200);
});

test('reject ambiguous, anonymous, third-party and non-OAuth sessions', async () => {
  for (const patch of [
    { is_anonymous: true }, { role: 'anon' }, { client_id: 'third-party' }, { amr: [] },
    { amr: [{ method: 'otp' }] }, { app_metadata: { providers: ['github', 'google'] } },
    { app_metadata: { provider: 'email' }, user_metadata: { provider: 'github' } },
  ]) {
    assert.equal((await request(userToken(alice, patch), githubUser(alice))).status, 403);
  }
  const removed = { id: alice, app_metadata: { provider: 'email' } };
  assert.equal((await request(userToken(alice), removed)).status, 403);
});

test('a retired login cannot enter any coordinator user route after valid GitHub Auth', async () => {
  for (const action of ['net.whoami','group.list','relay.pull','session.push']) {
    const r=await request(userToken(alice),githubUser(alice),action,200,false);
    assert.equal(r.status,403); assert.equal((await r.json()).code,'SESSION_RETIRED');
  }
});

test('password sessions require a verified matching email and active account', async () => {
  const app_metadata = { provider: 'email', providers: ['email'] };
  const email = 'alice@example.test';
  const user = { id: alice, email, email_confirmed_at: '2026-12-01T00:00:00Z', app_metadata };
  const token = userToken(alice, { email, app_metadata, amr: [{ method: 'password' }] });
  assert.equal((await request(token, user)).status, 200);
  assert.equal((await request(token, { ...user, email_confirmed_at: null })).status, 403);
  assert.equal((await request(token, { ...user, email: 'other@example.test' })).status, 403);
  assert.notEqual((await request(token, user, 'net.whoami', 200, false)).status, 200);
});

test('Apple ID token sessions need matching trusted provider and OAuth AMR', async () => {
  const app_metadata = { provider: 'apple', providers: ['apple'] };
  const user = { id: alice, app_metadata };
  const token = userToken(alice, { app_metadata });
  assert.equal((await request(token, user)).status, 200);
  assert.equal((await request(token, githubUser(alice))).status, 403);
  assert.equal((await request(userToken(alice, { app_metadata, amr: [{method:'password'}] }), user)).status, 403);
});

test('a linked account can use OAuth or verified password regardless of its first identity', async () => {
  const email = 'linked@example.test';
  const providers = ['github', 'apple', 'email'];
  for (const provider of providers) {
    const app_metadata = { provider, providers };
    const user = { id: alice, app_metadata, email, email_confirmed_at: '2026-01-01T00:00:00Z' };
    for (const method of ['oauth', 'password']) {
      const token = userToken(alice, { app_metadata, email, amr: [{ method }] });
      assert.equal((await request(token, user)).status, 200);
      assert.equal((await request(token, { ...user, id: 'another' })).status, 403);
    }
  }
});
