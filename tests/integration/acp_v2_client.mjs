// Official experimental v2 entrypoint (stable feature set). Stdout is reserved
// for the check_acp.py model barriers. Never put credentials in these messages.
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { createRequire } from "node:module";
import { join } from "node:path";
import { createInterface } from "node:readline";
import { Readable, Writable } from "node:stream";
import { pathToFileURL } from "node:url";

const [modules, binary, mode] = process.argv.slice(2);
const resolve = createRequire(join(modules, "..", "package.json"));
const entry = resolve.resolve("@agentclientprotocol/sdk/experimental/v2");
const { ClientApp, ndJsonStream, PROTOCOL_VERSION } = await import(entry);
assert.equal(PROTOCOL_VERSION, 2);
const client = new ClientApp();
const updates = [];
let changed;
client.onNotification("session/update", ({ params }) => {
  updates.push(params);
  changed?.();
});
if (!binary) {
  console.log("PASS  official preview v2 client loaded");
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
  assert.equal((await lines.next()).value, stage, "missing model barrier");
}

const cwd = process.cwd();
const create = () => agent.request("session/new", { cwd, mcpServers: [] });
const close = (sessionId) => agent.request("session/close", { sessionId });
const text = (value) => ({ type: "text", text: value });
const submission = (sessionId, value, extra = []) => ({
  sessionId, prompt: [text(value), ...extra], idempotencyKey: value,
});
const send = (params) => agent.request("session/prompt", params);
const states = (events) => events.filter((u) => u.sessionUpdate === "state_update");

function collect(sessionId) {
  return updates.splice(0).map(({ sessionId: owner, update }) => {
    assert.equal(owner, sessionId, "cross-session update");
    return update;
  });
}

async function freshSession() {
  const { sessionId } = await create();
  // The initial idle snapshot follows the session/new response. List is a
  // barrier, so a late snapshot cannot be confused with prompt completion.
  const { sessions } = await agent.request("session/list", { cwd });
  assert.deepEqual(sessions.map((s) => s.sessionId), [sessionId]);
  const initial = states(collect(sessionId));
  assert.equal(initial.length, 1);
  assert.equal(initial[0].state, "idle");
  assert.ok(!initial[0].stopReason);
  return sessionId;
}

// An acceptance response is independent of completion. Observe the transition
// through running, never a default idle snapshot from session/new.
async function completion(sessionId, reason) {
  while (!updates.some(({ update }) =>
    update.sessionUpdate === "state_update" && update.state === "idle" &&
    update.stopReason === reason)) {
    await new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error("missing idle state")), 25000);
      changed = () => { clearTimeout(timer); resolve(); };
    });
    changed = null;
  }
  const events = collect(sessionId);
  const transitions = states(events);
  assert.equal(transitions[0].state, "running");
  assert.equal(transitions.at(-1).state, "idle");
  assert.equal(transitions.at(-1).stopReason, reason);
  return events;
}

const receipts = new Set();
async function turn(params, expected) {
  const result = await send(params);
  assert.ok(result.messageId && typeof result.messageId === "string");
  assert.ok(!("stopReason" in result), "v1 turn result on v2 connection");
  const key = JSON.stringify([params.sessionId, result.messageId]);
  assert.ok(!receipts.has(key), "user message ID reused");
  receipts.add(key);
  const events = await completion(params.sessionId, "end_turn");
  const user = events.filter((event) => event.sessionUpdate === "user_message");
  assert.equal(user.length, 1);
  assert.equal(user[0].messageId, result.messageId);
  assert.deepEqual(user[0].content, params.prompt);
  const chunks = events.filter((event) => event.sessionUpdate === "agent_message_chunk");
  assert.ok(chunks.length > 0, "expected streaming text from this Harness");
  const id = chunks[0].messageId;
  assert.ok(id && typeof id === "string");
  assert.ok(chunks.every((part) => part.messageId === id && part.content.type === "text"));
  assert.ok(events.indexOf(user[0]) < events.indexOf(chunks[0]));
  assert.ok(events.indexOf(chunks.at(-1)) < events.indexOf(states(events).at(-1)));
  const answer = chunks.map((part) => part.content.text).join("");
  if (mode === "gguf") assert.equal(answer.trim(), expected);
  else assert.equal(answer, `ACP · 第 ${expected} 次回复`);
  return result.messageId;
}

async function verify() {
  const hello = await agent.request("initialize", {
    protocolVersion: PROTOCOL_VERSION, info: { name: "onagents-preview-test", version: "2" },
    capabilities: {},
  });
  assert.equal(hello.protocolVersion, 2);
  assert.equal(hello.info.name, "onagents-harness");
  assert.ok(hello.info.version);
  assert.ok(hello.capabilities?.session);
  assert.ok(!hello.capabilities.session.prompt?.image);
  assert.ok(!("agentCapabilities" in hello));
  if (mode === "gguf") {
    const sessionId = await freshSession();
    await turn(submission(sessionId, "请只输出 8 加 5 的阿拉伯数字结果。"), "13");
    await close(sessionId);
    return;
  }
  if (mode === "busy-close") {
    // The same temporary HOME was used for the first process.
    const previous = await agent.request("session/list", { cwd });
    assert.deepEqual(previous.sessions, [], "inherited sessions across processes");
    const sessionId = await freshSession();
    const params = submission(sessionId, "oa-close-only");
    const accepted = await send(params);
    assert.ok(accepted.messageId);
    await barrier("inference");
    await close(sessionId);
    // An active close must deliver its final state before replying.
    const events = collect(sessionId);
    assert.equal(events.at(-1).sessionUpdate, "state_update");
    assert.equal(events.at(-1).state, "idle");
    assert.equal(events.at(-1).stopReason, "cancelled");
    assert.ok(!events.some((u) => u.sessionUpdate === "agent_message_chunk"));
    return;
  }
  await assert.rejects(agent.request("session/new", {
    cwd: process.cwd(), mcpServers: [], additionalDirectories: [process.cwd()],
  }), { code: -32602 });
  await assert.rejects(agent.request("session/new", {
    cwd: "/bad\u0000path", mcpServers: [],
  }), { code: -32602 });
  const first = (await create()).sessionId;
  const second = (await create()).sessionId;
  assert.ok(first && second && first !== second);
  const { sessions } = await agent.request("session/list", { cwd });
  assert.deepEqual(sessions.map((s) => s.sessionId).sort(), [first, second].sort());
  assert.ok(sessions.every((s) => s.cwd === cwd));
  updates.length = 0;
  const firstPrompt = submission(first, "oa-first-only", [{
    type: "resource_link", name: "引用示例",
    uri: pathToFileURL(join(cwd, "oa-reference.txt")).href,
  }]);
  await assert.rejects(send({ ...firstPrompt, idempotencyKey: "" }), { code: -32602 });
  await assert.rejects(send({ ...firstPrompt, idempotencyKey: "a".repeat(256) }), { code: -32602 });
  const original = await turn(firstPrompt, 1);
  assert.equal((await send(firstPrompt)).messageId, original);
  await turn(submission(second, "oa-second-only"), 2);
  await barrier("hold");
  const held = submission(first, "oa-cancel-only");
  const accepted = await send(held);
  assert.ok(accepted.messageId && accepted.messageId !== original);
  await barrier("inference");
  await agent.notify("session/cancel", { sessionId: second });
  const pending = submission(first, "oa-never-inserted");
  const queued = [send(pending), send(pending)].map((reply) =>
    assert.rejects(reply, { code: -32800 }));
  // The already accepted key is a barrier for both held requests.
  assert.equal((await send(held)).messageId, accepted.messageId);
  assert.ok(!states(updates.map((item) => item.update)).some((s) => s.state === "idle"));
  await agent.notify("session/cancel", { sessionId: first });
  await Promise.all(queued);
  const cancelled = await completion(first, "cancelled");
  assert.equal(cancelled.filter((e) => e.sessionUpdate === "user_message").length, 1);
  assert.ok(cancelled.some((e) => e.sessionUpdate === "user_message" &&
    e.messageId === accepted.messageId));
  assert.ok(!cancelled.some((e) => e.sessionUpdate.startsWith("agent_message")));
  await barrier("cancelled");

  await close(first);
  await assert.rejects(send(submission(first, "closed")), { code: -32002 });
  const resume = (replayFrom) => agent.request("session/resume", {
    sessionId: first, cwd, mcpServers: [], replayFrom,
  });
  await assert.rejects(agent.request("session/resume", {
    sessionId: first, cwd, mcpServers: [], additionalDirectories: [cwd],
  }), { code: -32602 });
  await assert.rejects(resume({ type: "_unsupported" }), { code: -32602 });
  assert.equal(updates.length, 0, "failed replay emitted history");
  await resume({ type: "start" });
  const replay = collect(first);
  assert.ok(!JSON.stringify(replay).includes("oa-never-inserted"));
  assert.equal(replay.filter((e) => e.sessionUpdate === "replay_complete").length, 1);
  assert.equal(replay.at(-2).sessionUpdate, "replay_complete");
  assert.equal(states(replay).length, 1, "replayed a historical state snapshot");
  assert.equal(replay.at(-1).sessionUpdate, "state_update");
  assert.equal(replay.at(-1).state, "idle");
  assert.ok(replay.some((e) => e.sessionUpdate === "user_message" && e.messageId === original));
  assert.ok(replay.some((e) => e.sessionUpdate === "agent_message" &&
    e.content?.some((b) => b.text === "ACP · 第 1 次回复")));
  assert.equal((await send(firstPrompt)).messageId, original);
  await close(first);
  await resume();
  const snapshot = collect(first);
  assert.equal(snapshot.length, 1);
  assert.equal(snapshot[0].sessionUpdate, "state_update");
  assert.equal(snapshot[0].state, "idle");
  await turn(submission(first, "oa-resumed"), 4);
  await close(first);
  await close(second);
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
