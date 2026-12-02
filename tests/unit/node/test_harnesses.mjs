// Verifies agent harness adapters (Command Code, OpenCode v1/v2, and Reporter)
// translate lifecycle/interaction events into isolated XDG state records without leaking prompts.
import assert from "node:assert/strict"
import { mkdtempSync, readdirSync, readFileSync, rmSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import test from "node:test"
import commandcode from "../../../src/agents/harnesses/commandcode.mjs"
import { legacyPlugin, setup } from "../../../src/agents/harnesses/opencode.mjs"
import { createReporter } from "../../../src/agents/Reporter.mjs"

// Creates an isolated XDG_STATE_HOME directory for a test and returns a record lookup helper by sessionId.
function fixture(t) {
  const directory = mkdtempSync(join(tmpdir(), "island-harness-"))
  const previous = process.env.XDG_STATE_HOME
  process.env.XDG_STATE_HOME = directory
  t.after(() => {
    if (previous === undefined) delete process.env.XDG_STATE_HOME
    else process.env.XDG_STATE_HOME = previous
    rmSync(directory, { recursive: true, force: true })
  })
  return (id) => {
    const records = readdirSync(join(directory, "omarchy/island-agents"))
      .filter((file) => file.endsWith(".json"))
      .map((file) => JSON.parse(readFileSync(join(directory, "omarchy/island-agents", file))))
    return records.find((record) => record.sessionId === id)
  }
}

test("Command Code observes runs, concurrent questions, failure and session replacement", (t) => {
  const read = fixture(t)
  const handlers = new Map()
  let heartbeat, end
  commandcode({ on: (name, fn) => handlers.set(name, fn), clock: { every: (_, fn) => { heartbeat = fn } },
    hooks: (hooks) => { end = hooks.onSessionEnd } })
  const emit = (name, event = {}) => handlers.get(name)(event)
  // Drive a Command Code session through overlapping interactions, interruption, shutdown, error, and recovery.
  emit("run_start", { sessionId: "first", prompt: "PRIVATE" })
  assert.equal(read("first").phase, "working")
  emit("interaction_requested"); emit("interaction_requested")
  emit("interaction_resolved")
  assert.equal(read("first").phase, "waiting")
  emit("interaction_resolved")
  assert.equal(read("first").phase, "working")
  heartbeat()
  emit("interrupted")
  emit("run_end", { result: { stopReason: "end_turn" } })
  assert.equal(read("first").phase, "interrupted")
  emit("session_shutdown")
  assert.equal(read("first").phase, "offline")
  emit("run_start", { sessionId: "second" })
  emit("run_error")
  emit("run_end")
  assert.equal(read("second").phase, "error")
  emit("run_start", { sessionId: "second" })
  emit("run_end", { result: { stopReason: "end_turn" } })
  assert.equal(read("second").phase, "ready")
  assert.ok(!JSON.stringify(read("first")).includes("PRIVATE"))
  end()
})

test("OpenCode 1 lifecycle and overlapping permissions do not finish another session", async (t) => {
  const read = fixture(t)
  const plugin = await legacyPlugin()
  const emit = (type, properties) => plugin.event({ event: { type, properties } })
  // Ensure session "one" overlapping permissions do not block or get cleared by session "two" finishing.
  await plugin["chat.message"]({ sessionID: "one" })
  await plugin["chat.message"]({ sessionID: "two" })
  await emit("permission.asked", { sessionID: "one", id: "p1" })
  await emit("permission.asked", { sessionID: "one", id: "p2" })
  await emit("permission.replied", { sessionID: "one", requestID: "p1" })
  assert.equal(read("one").phase, "waiting")
  await emit("permission.replied", { sessionID: "one", requestID: "p2" })
  assert.equal(read("one").phase, "working")
  await emit("session.idle", { sessionID: "two" })
  assert.equal(read("two").phase, "ready")
  assert.equal(read("one").phase, "working")
  await emit("session.error", { sessionID: "one", error: { name: "MessageAbortedError" } })
  await emit("session.idle", { sessionID: "one" })
  assert.equal(read("one").phase, "interrupted")
  await emit("session.deleted", { info: { id: "one" } })
  await emit("session.deleted", { info: { id: "two" } })
})

test("OpenCode 2 event stream, forms, errors and cleanup use current wire format", async (t) => {
  const read = fixture(t)
  let prompt, push, dispose = false
  // Simulate the OpenCode 2 async event stream and hook registration.
  const queue = []
  const controller = new AbortController()
  const cleanup = await setup({ session: { hook: async (_, fn) => {
    prompt = fn
    return { dispose: () => { dispose = true } }
  } }, event: { subscribe: async function* ({ signal }) {
    signal.addEventListener("abort", () => { controller.abort(); push?.() })
    while (!signal.aborted) {
      if (!queue.length) await new Promise((resolve) => { push = resolve })
      while (queue.length) yield queue.shift()
    }
  } } })
  const emit = async (type, data) => {
    queue.push({ id: Math.random().toString(), type, data })
    push?.()
    await new Promise((resolve) => setImmediate(resolve))
  }
  // Verify form waits/replies, redacted failures, and reference-counted cleanup across two plugin instances.
  prompt({ sessionID: "v2", prompt: { text: "PRIVATE" } })
  await emit("session.execution.started", { sessionID: "v2" })
  await emit("form.created", { form: { id: "form1", sessionID: "v2" } })
  assert.equal(read("v2").phase, "waiting")
  await emit("form.replied", { id: "form1", sessionID: "v2" })
  assert.equal(read("v2").phase, "working")
  await emit("session.execution.failed", { sessionID: "v2", error: { message: "PRIVATE" } })
  await emit("session.status", { sessionID: "v2", status: { type: "idle" } })
  await emit("permission.replied", { sessionID: "v2", requestID: "old" })
  assert.equal(read("v2").phase, "error")
  assert.ok(!JSON.stringify(read("v2")).includes("PRIVATE"))
  const otherCleanup = await setup({ session: { hook: async () => ({ dispose() {} }) },
    event: { subscribe: async function* ({ signal }) {
      await new Promise((resolve) => signal.addEventListener("abort", resolve))
    } } })
  cleanup()
  await new Promise((resolve) => setImmediate(resolve))
  assert.equal(read("v2").phase, "error", "unloading one folder must preserve other instances")
  otherCleanup()
  await new Promise((resolve) => setImmediate(resolve))
  assert.equal(read("v2").phase, "offline")
  assert.ok(dispose)
})

test("reporter heartbeat preserves selection timestamp and safely hashes identifiers", (t) => {
  // Heartbeats must not advance changedAt, and path-traversal session IDs must hash safely inside the state dir.
  const read = fixture(t)
  const reporter = createReporter("custom")
  t.after(reporter.close)
  reporter.report("../../escape", "working")
  const first = read("../../escape")
  reporter.heartbeat()
  assert.equal(read("../../escape").changedAt, first.changedAt)
  assert.equal(first.ownerPid, process.pid)
})
