import { isIPv4 } from 'node:net';
import { server } from './server.ts';

const address = process.env.STUN_BIND ?? '127.0.0.1';
const port = Number(process.env.STUN_PORT ?? '3478');
if (!isIPv4(address) || !Number.isInteger(port) || port < 1 || port > 65535) {
  throw new Error('Expected STUN_BIND IPv4 and STUN_PORT 1..65535');
}
const socket = server();
socket.on('error', (err: NodeJS.ErrnoException) => {
  console.error('STUN socket error', err.code);
  process.exit(1);
});
socket.bind(port, address, () => console.log('STUN Binding UDP listening on %s:%d', address, port));
for (const signal of ['SIGINT', 'SIGTERM']) process.once(signal, () => socket.close());
