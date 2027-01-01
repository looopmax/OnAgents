import { createSocket, type RemoteInfo } from 'node:dgram';

const cookie = 0x2112a442;

// Only the attribute-free IPv4 Binding request sent by onagents-network.
// Never copy arbitrary attributes or accept a caller-specified reply address.
export function binding(request: Buffer, peer: Pick<RemoteInfo, 'address' | 'port'>) {
  if (request.length !== 20 || request.readUInt32BE(0) !== 0x00010000 ||
      request.readUInt32BE(4) !== cookie || peer.port === 0) return;
  const reply = Buffer.alloc(32);
  reply.writeUInt32BE(0x0101000c, 0);
  request.copy(reply, 4, 4, 20);
  reply.writeUInt32BE(0x00200008, 20);
  reply.writeUInt16BE(1, 24);
  reply.writeUInt16BE(peer.port ^ (cookie >>> 16), 26);
  peer.address.split('.').forEach((octet, i) => {
    reply[28 + i] = Number(octet) ^ request[4 + i];
  });
  return reply;
}

// Bound both emitted packets and memory used to track distinct sources.
export function limiter() {
  let window = -1;
  let sent = 0;
  const counts = new Map<string, number>();
  return (ip: string, now = performance.now()) => {
    const second = Math.floor(now / 1000);
    if (second !== window) {
      counts.clear();
      sent = 0;
      window = second;
    }
    const count = counts.get(ip) ?? 0;
    if (sent >= 500 || count >= 20) return false;
    counts.set(ip, count + 1);
    sent++;
    return true;
  };
}

export function server() {
  const socket = createSocket('udp4');
  const allow = limiter();
  socket.on('message', (packet, peer) => {
    const response = binding(packet, peer);
    if (!response || !allow(peer.address)) return;
    // Per-datagram send failures must not take down the listener.
    socket.send(response, peer.port, peer.address, () => {});
  });
  return socket;
}
