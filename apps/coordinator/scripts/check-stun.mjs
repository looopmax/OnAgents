// Run from any directory with Node 24 and the workspace Rust toolchain.
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { server } from '../stun/server.ts';

const listener = server();
try {
  listener.bind(0, '127.0.0.1');
  await once(listener, 'listening');
  const child = spawn('cargo', ['run', '--locked', '-p', 'onagents-network',
    '--example', 'stun_loopback'], {
    cwd: new URL('../../../', import.meta.url),
    env: { ...process.env, STUN_PORT: String(listener.address().port) },
    stdio: 'inherit',
  });
  const [code] = await once(child, 'exit');
  process.exitCode = code ?? 1;
} finally {
  listener.close();
}
