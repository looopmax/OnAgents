import test from 'node:test';
import assert from 'node:assert/strict';
import { createSocket } from 'node:dgram';
import { once } from 'node:events';
import { binding, limiter, server } from '../stun/server.ts';

const request = Buffer.from('000100002112a4420102030405060708090a0b0c', 'hex');
const peer = {address: '192.0.2.1', port: 3478};

test('IPv4 Binding preserves the transaction and encodes only the observed source', () => {
  assert.equal(binding(request, peer)?.toString('hex'),
    '0101000c2112a4420102030405060708090a0b0c0020000800012c84e112a643');
  for (const offset of [0, 1, 2, 3, 4, 7]) {
    const bad = Buffer.from(request);
    bad[offset] ^= 1;
    assert.equal(binding(bad, peer), undefined);
  }
  for (const size of [0, 19, 21, 512]) assert.equal(binding(Buffer.alloc(size), peer), undefined);
});

test('rate limit bounds each source and total responses, and resets', () => {
  const allow = limiter();
  for (let i = 0; i < 20; i++) assert.ok(allow('a', 0));
  assert.ok(!allow('a', 999));
  for (let i = 0; i < 480; i++) assert.ok(allow(String(i), 999));
  assert.ok(!allow('b', 999));
  assert.ok(allow('a', 1000));
});

test('real UDP response returns to requesting socket', {timeout: 3000}, async t => {
  const listener = server();
  const client = createSocket('udp4');
  t.after(() => { listener.close(); client.close(); });
  listener.bind(0, '127.0.0.1');
  client.bind(0, '127.0.0.1');
  await Promise.all([once(listener, 'listening'), once(client, 'listening')]);
  const received = once(client, 'message');
  client.send(request, listener.address().port, '127.0.0.1');
  const [reply, from] = await received;
  assert.equal(from.port, listener.address().port);
  assert.deepEqual(reply, binding(request, client.address()));
});
