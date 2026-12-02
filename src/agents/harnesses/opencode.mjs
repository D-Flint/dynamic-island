// OpenCode lifecycle adapter for Dynamic Island supporting both OpenCode 1.x and 2.x plugins.
import { createReporter } from "../Reporter.mjs"

// Build shared per-session phase/pending state and translate OpenCode events into Island phases.
function adapter() {
  const reporter = createReporter("opencode")
  const pending = new Map()
  const terminal = new Map()
  // Latch terminal outcomes until a new working turn begins and override working with waiting when prompts are open.
  function report(id, phase) {
    if (phase === "working") terminal.delete(id)
    if (phase === "error" || phase === "interrupted") terminal.set(id, phase)
    if (phase === "ready" && terminal.has(id)) phase = terminal.get(id)
    if (phase !== "working" && phase !== "waiting") pending.delete(id)
    reporter.report(id, phase === "working" && pending.get(id)?.size ? "waiting" : phase)
  }
  // Map OpenCode session lifecycle and permission/question/form events into Dynamic Island phases.
  function event(event) {
    const p = event?.data ?? event?.properties ?? {}
    const id = p.sessionID ?? p.info?.id ?? p.form?.sessionID
    switch (event?.type) {
      case "session.status":
        if (p.status?.type === "idle") report(id, "ready")
        else if (["busy", "retry"].includes(p.status?.type) && !terminal.has(id)) report(id, "working")
        break
      case "session.execution.started": report(id, "working"); break
      case "session.idle":
      case "session.execution.succeeded": report(id, "ready"); break
      case "session.execution.interrupted": report(id, "interrupted"); break
      case "session.execution.failed": report(id, "error"); break
      case "session.error": report(id, p.error?.name === "MessageAbortedError" ? "interrupted" : "error"); break
      case "session.deleted": report(id, "offline"); break
      case "permission.asked":
      case "question.asked":
      case "form.created":
      case "session.form.requested": {
        const requests = pending.get(id) ?? new Set()
        requests.add(p.id ?? p.requestID ?? p.formID ?? p.form?.id ?? event.type)
        pending.set(id, requests)
        report(id, "waiting")
        break
      }
      case "permission.replied":
      case "question.replied":
      case "question.rejected":
      case "form.replied":
      case "form.cancelled":
      case "session.form.replied":
      case "session.form.cancelled":
        if (!pending.has(id)) break
        pending.get(id)?.delete(p.requestID ?? p.id ?? p.formID)
        report(id, "working")
        break
    }
  }
  return { report, event, close: reporter.close }
}

// OpenCode 1.x function plugin (kept for older installations).
export async function legacyPlugin() {
  const state = adapter()
  return {
    "chat.message": async (input) => state.report(input?.sessionID, "working"),
    event: async ({ event }) => state.event(event),
  }
}

// OpenCode 2.x server plugin. The stream contains lifecycle metadata only here.
export async function setup(ctx) {
  // OpenCode loads an instance for each location; all see the server stream.
  // Share reporting and event IDs so unloading one folder cannot clear another.
  // Reference-count the shared globalThis runtime so unloading one workspace leaves active ones running.
  const key = Symbol.for("dynamic-island.opencode.runtime")
  const shared = globalThis[key] ??= { state: adapter(), seen: new Set(), references: 0 }
  shared.references++
  const state = shared.state
  let released = false
  function release() {
    if (released) return
    released = true
    if (--shared.references === 0) {
      state.close()
      delete globalThis[key]
    }
  }
  // Register prompt hook and stream server events with bounded ID deduplication.
  const stop = new AbortController()
  let registration
  try {
    registration = await ctx.session.hook("prompt", (e) => state.report(e.sessionID, "working"))
  } catch (error) { release(); throw error }
  const seen = shared.seen
  void (async () => {
    try {
      for await (const event of ctx.event.subscribe({ signal: stop.signal })) {
        if (stop.signal.aborted) break
        if (event.id && seen.has(event.id)) continue
        if (event.id) seen.add(event.id)
        if (seen.size > 1000) seen.delete(seen.values().next().value)
        state.event(event)
      }
    } catch {
      // On disconnect show Unavailable; a new runtime owns its own reporter.
    } finally { release() }
  })()
  return () => { stop.abort(); release(); void registration?.dispose() }
}

// The installer wraps setup with OpenCode 2's native Plugin.define, or selects
// legacyPlugin for OpenCode 1. This module is outside plugin auto-discovery.
