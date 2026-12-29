// Test only. The production N-API bridge has no command line or stdio access.
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { once } from 'node:events';

const [, , addon, root, mode] = process.argv;
const api = createRequire(import.meta.url)(addon);
const sync = () => Uint8Array.of(8, 3);
const stop = Uint8Array.of(8, 3, 18, 1, 115, 24, 12);
let owner = await api.enter(root);
assert.ok(owner > 0);

async function resume() {
  assert.equal(await api.leave(owner), 0);
  assert.equal(await api.exchange(owner, sync()), -2);
  owner = await api.enter(root);
  assert.ok(owner > 0);
}

if (mode === '--verify') {
  for (const invalid of ['', 'a'.repeat(4097), root + '\0x', null]) {
    assert.throws(() => api.enter(invalid), /invalid/);
  }
  for (const id of [0, -1, 1.1, NaN, Infinity, 2 ** 53, '1']) {
    assert.throws(() => api.restart(id), /invalid/);
  }
  for (const invalid of [null, new Uint8Array(), new Uint8Array(65537), new Int32Array(2)]) {
    assert.throws(() => api.exchange(owner, invalid), /invalid/);
  }
  const first = await api.exchange(owner, sync());
  assert.deepEqual(first.slice(0, 2), sync());
  const larger = Uint8Array.of(99, 8, 3, 99);
  const pending = api.exchange(owner, larger.subarray(1, 3));
  larger.fill(255);
  assert.deepEqual(await pending, first);
  console.log('PASS  copied views, reply bytes, owner and length checks');
  const stale = owner;
  owner = await api.enter(root);
  assert.notEqual(owner, stale);
  assert.equal(await api.leave(stale), -2);
  assert.deepEqual(await api.exchange(owner, sync()), first);
  assert.deepEqual(await api.exchange(owner, stop), Uint8Array.of(8, 3, 32, 1));
  await resume();
  assert.equal(await api.exchange(owner, sync()), -3);
  assert.equal(await api.restart(owner), 0);
  assert.deepEqual(await api.exchange(owner, sync()), first);
  console.log('PASS  stale detach, sticky stop, explicit restart and recovery');
} else {
  let pending = Buffer.alloc(0);
  for await (const block of process.stdin) {
    pending = Buffer.concat([pending, block]);
    while (pending.length >= 4) {
      const size = pending.readUInt32BE(0);
      assert.ok(size <= 65536);
      if (pending.length < 4 + size) break;
      let reply = new Uint8Array();
      if (size === 0) {
        await resume();
      } else {
        reply = await api.exchange(owner, pending.subarray(4, size + 4));
        assert.ok(reply instanceof Uint8Array && reply.length > 0 && reply.length <= 1048576);
      }
      pending = pending.subarray(4 + size);
      const header = Buffer.alloc(4);
      header.writeUInt32BE(reply.length);
      if (!process.stdout.write(Buffer.concat([header, reply]))) await once(process.stdout, 'drain');
    }
  }
  assert.equal(pending.length, 0);
}
assert.equal(await api.leave(owner), 0);
