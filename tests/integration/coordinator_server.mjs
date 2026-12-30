// Serve the exact Edge entry point behind the disposable loopback test gateway.
import { createServer } from 'node:http';
import coordinator from '../../supabase/functions/coordinator/index.ts';

const server = createServer(async (req, res) => {
  try {
    const input = new Request(new URL(req.url, 'http://127.0.0.1'), {
      method: req.method, headers: req.headers,
      ...(req.method === 'POST' ? {body: req, duplex: 'half'} : {}),
    });
    const output = await coordinator.fetch(input);
    res.writeHead(output.status, Object.fromEntries(output.headers));
    res.end(Buffer.from(await output.arrayBuffer()));
  } catch {
    res.writeHead(500);
    res.end();
  }
});
server.listen(0, '127.0.0.1', () => process.stdout.write(String(server.address().port) + '\n'));
