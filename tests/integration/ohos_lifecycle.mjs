// Run the non-UI ArkTS logic unchanged with Node's built-in type stripping.
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { HarnessQueue } from './HarnessQueue.mts';
import { isGitHubLogin } from './GitHubURL.mts';
import { SessionStore } from './SessionStore.mts';

const [, , addon, root] = process.argv;
const native = createRequire(import.meta.url)(addon);
const sync = () => Uint8Array.of(8, 3);
const old = new HarnessQueue(native);
assert.equal(await old.request(sync()), -2);
old.foreground(root);
old.foreground(root);
const first = await old.request(sync());
assert.deepEqual(first.slice(0, 2), sync());
assert.equal(await old.request(new Uint8Array()), -1);
assert.equal(await old.request(new Uint8Array(65537)), -1);
old.background();

let opened;
let resume;
const observed = new Promise((resolve) => { opened = resolve; });
const gate = new Promise((resolve) => { resume = resolve; });
let jobs = 0;
const stalled = new HarnessQueue({
  enter: native.enter,
  leave: native.leave,
  restart: native.restart,
  async exchange(id, input) {
    ++jobs;
    opened();
    await gate;
    return native.exchange(id, input);
  },
});
stalled.foreground(root);
const pending = stalled.request(sync());
await observed;
const queued = Array.from({ length: 15 }, () => stalled.request(sync()));
assert.equal(await stalled.request(sync()), -5);
const next = new HarnessQueue(native);
next.foreground(root);
stalled.background();
old.background();
resume();
assert.equal(await pending, -2);
assert.deepEqual(await Promise.all(queued), Array(15).fill(-2));
assert.equal(jobs, 1);
assert.deepEqual(await next.request(sync()), first);
assert.deepEqual(await next.request(Uint8Array.of(8, 3, 18, 1, 115, 24, 12)), Uint8Array.of(8, 3, 32, 1));
next.background();
next.foreground(root);
assert.equal(await next.request(sync()), -3);
assert.equal(await next.request(null), 0);
assert.deepEqual(await next.request(sync()), first);
next.background();
console.log('PASS  Ability queue: duplicate activation, stale callbacks, backpressure and explicit restart');

const auth = 'https://unit.invalid/auth/v1/authorize?provider=github&redirect_to=' +
  'http%3A%2F%2F127.0.0.1%3A53682%2Fauth%2Fcallback&code_challenge=' + 'A'.repeat(43) +
  '&code_challenge_method=s256';
assert.ok(isGitHubLogin(auth));
for (const bad of ['http:', 'file:', 'javascript:']) {
  assert.equal(isGitHubLogin(auth.replace('https:', bad)), false);
}
for (const key of ['unit.invalid', 'authorize', 'github', '53682', 's256', 'A'.repeat(43)]) {
  assert.equal(isGitHubLogin(auth.replace(key, 'x:y')), false);
}
for (const extra of ['&provider=github', '#access_token=secret', '\n']) {
  assert.equal(isGitHubLogin(auth + extra), false);
}
console.log('PASS  browser URL: fixed GitHub PKCE return, no credentials or alternate routes');

// Asset Store itself needs a device. These tests cover the production
// rotation protocol, including mid-write failure and pointer corruption.
const records = [new Map(), new Map(), new Map()];
let fail = -1;
const sessions = new SessionStore({
  async get(slot, index) { return records[slot].get(index) ?? null; },
  async put(slot, index, value) {
    assert.ok(value.length > 0 && value.length <= 1024);
    if (index === fail) throw new Error('storage');
    records[slot].set(index, value.slice());
  },
  async remove(slot) { records[slot].clear(); },
});
assert.equal(await sessions.read(), null);
const before = new TextEncoder().encode('私聊'.repeat(480));
await sessions.save(before);
const after = new Uint8Array(65536).fill(192);
fail = 3;
await assert.rejects(sessions.save(after));
assert.deepEqual(await sessions.read(), before);
fail = -1;
await sessions.save(after);
assert.deepEqual(await sessions.read(), after);
assert.equal(records[0].size, 0);
await assert.rejects(sessions.save(new Uint8Array(65537)));
assert.deepEqual(await sessions.read(), after);
records[1].delete(2);
await assert.rejects(sessions.read());
records[2].set(0, Uint8Array.of(1, 6, 0, 0, 2));
await assert.rejects(sessions.read());
await sessions.save(null);
await sessions.save(null);
assert.equal(await sessions.read(), null);
assert.ok(records.every((set) => set.size === 0));
console.log('PASS  protected record rotation: interrupted writes, truncation, bounds and logout');
