// Run with tool/check_acp.py. Stdout is a private barrier with the model fixture.
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { createRequire } from "node:module";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { createInterface } from "node:readline";
import { Readable, Writable } from "node:stream";

const [modules, binary, mode] = process.argv.slice(2);
const resolve = createRequire(join(modules, "..", "package.json"));
const sdk = "@agentclientprotocol/sdk";
const entry = resolve.resolve(sdk, { paths: [join(modules, "..")] });
const { ClientApp, ndJsonStream, PROTOCOL_VERSION } = await import(entry);
assert.equal(PROTOCOL_VERSION, 1);
const client = new ClientApp();
const updates = [];
client.onNotification("session/update", ({ params }) => updates.push(params));
if (!binary) {
  console.log("PASS  official stable v1 client loaded");
  process.exit(0);
}

const child = spawn(binary, ["--acp"], { stdio: ["pipe", "pipe", "inherit"] });
const exited = new Promise((resolve, reject) => {
  child.once("error", reject);
  child.once("exit", (code, signal) => resolve({ code, signal }));
});
const connection = client.connect(
  ndJsonStream(Writable.toWeb(child.stdin), Readable.toWeb(child.stdout)),
);
const { agent } = connection;
const lines = createInterface({ input: process.stdin })[Symbol.asyncIterator]();
async function barrier(stage) {
  console.log(stage);
  const next = await lines.next();
  assert.equal(next.value, stage, "model fixture did not confirm stage");
}

const create = () => agent.request("session/new", { cwd: process.cwd(), mcpServers: [] });
const prompt = (sessionId, text, extra = []) =>
  agent.request("session/prompt", { sessionId, prompt: [{ type: "text", text }, ...extra] });

async function turn(sessionId, text, expected, extra = []) {
  const result = await prompt(sessionId, text, extra);
  assert.equal(result.stopReason, "end_turn");
  const fragments = [];
  for (const { sessionId: owner, update } of updates.splice(0)) {
    assert.equal(owner, sessionId);
    if (update.sessionUpdate === "agent_message_chunk") {
      assert.equal(update.content.type, "text");
      fragments.push(update.content.text);
    }
  }
  const answer = fragments.join("");
  if (mode === "gguf") assert.equal(answer.trim(), expected);
  else assert.equal(answer, `ACP · 第 ${expected} 次回复`);
}

async function verify() {
  await assert.rejects(create());
  const init = await agent.request("initialize", {
    protocolVersion: PROTOCOL_VERSION,
    clientInfo: { name: "onagents-integration", version: "1" },
    clientCapabilities: {},
  });
  assert.equal(init.protocolVersion, 1);
  assert.equal(init.agentInfo.name, "onagents-harness");
  assert.deepEqual(init.authMethods, []);
  const caps = init.agentCapabilities;
  assert.ok(!caps.loadSession && !caps.promptCapabilities?.image &&
    !caps.promptCapabilities?.audio && !caps.promptCapabilities?.embeddedContext);
  await assert.rejects(agent.request("unknown/method", {}), { code: -32601 });
  await assert.rejects(agent.request("session/new", { cwd: "relative", mcpServers: [] }));

  await assert.rejects(agent.request("session/new", {
    cwd: process.cwd(), mcpServers: [], additionalDirectories: [process.cwd()],
  }), { code: -32602 });
  await assert.rejects(agent.request("session/new", {
    cwd: "/bad\u0000path", mcpServers: [],
  }), { code: -32602 });
  const first = (await create()).sessionId;
  if (mode === "gguf") {
    await turn(first, "请只输出 7 加 4 的阿拉伯数字结果。", "11");
    return;
  }
  const second = (await create()).sessionId;
  assert.ok(first && second && first !== second);
  await assert.rejects(agent.request("session/prompt", {
    sessionId: first, prompt: [{ type: "image", data: "YQ==", mimeType: "image/png" }],
  }));
  for (const invalid of ["  ", "中".repeat(1501), "safe\u0000suffix"]) {
    await assert.rejects(prompt(first, invalid), { code: -32602 });
  }
  await assert.rejects(prompt(first, "ignored", [{
    type: "resource_link", name: "链接", uri: "not a uri",
  }]));
  await turn(first, "oa-first-only", 1, [{
    type: "resource_link",
    name: "引用示例",
    uri: pathToFileURL(join(process.cwd(), "oa-reference.txt")).href,
  }]);
  await turn(second, "oa-second-only", 2);
  await barrier("hold");
  const blocked = prompt(first, "oa-cancel-only");
  await barrier("inference");
  // A cancellation for another session must not interrupt this turn.
  await agent.notify("session/cancel", { sessionId: second });
  await assert.rejects(prompt(second, "busy"), { code: -32001 });
  await agent.notify("session/cancel", { sessionId: first });
  assert.equal((await blocked).stopReason, "cancelled");
  assert.ok(!updates.some(({ update }) => update.sessionUpdate === "agent_message_chunk"));
  await barrier("cancelled");
  await turn(first, "oa-resumed", 4);
}

try {
  await verify();
  child.stdin.end();
  assert.deepEqual(await exited, { code: 0, signal: null });
  console.log("PASS");
} finally {
  connection.close();
  if (child.exitCode === null && child.signalCode === null) child.kill();
}
