// bun tool/serve_progress.ts [port] — local read-only progress page.
// Only explicit public documents and counters should be visible to a browser.
import { resolve } from "node:path";
import { statSync } from "node:fs";

const root = resolve(import.meta.dir, "..");
const port = Number(process.argv[2] || 4381);
if (!Number.isInteger(port) || port < 1024 || port > 65535) throw Error("Invalid port");
const checklist = resolve(root, "docs/todo.html");
const latest = Bun.file(resolve(root, "dist/live-state.json"));
const snapshot = Bun.file(resolve(root, "docs/live-baseline.json"));
const soak = Bun.file(resolve(root, "docs/host-soak.json"));
const pages = new Map([
  ["/", "docs/live.html"],
  ["/ship12-trial.html", "docs/ship12-trial.html"],
  ["/progress.html", "dist/OnAgents-Seven-Stages.html"],
]);
const headers = {
  "Cache-Control": "no-store",
  "X-Content-Type-Options": "nosniff",
  "Referrer-Policy": "no-referrer",
  "Content-Security-Policy": [
    "default-src 'none'",
    "script-src 'unsafe-inline'",
    "style-src 'unsafe-inline'",
    "img-src 'self' data:",
    "connect-src 'self'",
    "frame-src 'self'",
    "object-src 'none'",
    "base-uri 'none'",
    "frame-ancestors 'none'",
  ].join("; "),
};

function revision() {
  return String(statSync(checklist).mtimeMs);
}

async function state() {
  const version = revision();
  const html = await Bun.file(checklist).text();
  const tasks = Array.from(
    html.matchAll(/<article class="task" data-id="([^"]+)"[^>]+data-base="([^"]+)"/g),
  );
  if (!tasks.length || revision() !== version) throw Error("Checklist updating");
  const totals = { total: tasks.length, done: 0, verify: 0, hold: 0 };
  for (const [, , status] of tasks) {
    if (status === "done" || status === "verify" || status === "hold") totals[status]++;
  }
  const live = await latest.exists();
  const data = await (live ? latest : snapshot).json();
  const acp = tasks
    .filter(([, id]) => id.startsWith("ACP-"))
    .map(([, id, status]) => ({ id, status }));
  return {
    ...data,
    totals,
    acp,
    soak: await soak.json(),
    revision: version,
    live,
    now: new Date().toISOString(),
  };
}

const server = Bun.serve({
  hostname: "127.0.0.1",
  port,
  async fetch(req) {
    const host = req.headers.get("host");
    if (host !== "127.0.0.1:" + port && host !== "localhost:" + port)
      return new Response("Forbidden", { status: 403, headers });
    if (req.method !== "GET" && req.method !== "HEAD")
      return new Response(null, { status: 405, headers });
    const path = new URL(req.url).pathname;
    try {
      if (path === "/status.json") return Response.json(await state(), { headers });
      if (path === "/todo.html") {
        // Opt in only the standalone loopback page. File copies and the
        // embedded task list in the seven-stage guide remain fully offline.
        const version = revision();
        const html = await Bun.file(checklist).text();
        if (!html.trimEnd().endsWith("</html>") || revision() !== version)
          throw Error("Checklist updating");
        return new Response(
          html
            .replace(
              "default-src 'none'; script-src",
              "default-src 'none'; connect-src 'self'; script-src",
            )
            .replace("<html ", '<html data-local-revision="' + version + '" '),
          { headers: { ...headers, "Content-Type": "text/html; charset=utf-8" } },
        );
      }
      const page = pages.get(path);
      if (page) {
        const file = Bun.file(resolve(root, page));
        if (await file.exists()) return new Response(file, { headers });
        return new Response("Run python3 tool/build_progress.py --sync", { status: 503, headers });
      }
      return new Response(null, { status: 404, headers });
    } catch {
      return new Response("Refreshing", { status: 503, headers });
    }
  },
});
console.log("OnAgents progress " + server.url);
