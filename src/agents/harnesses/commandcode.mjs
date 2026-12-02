// Command Code ModApi lifecycle adapter for Dynamic Island agent status reporting.
import { createReporter } from "../Reporter.mjs"

// Command Code ModApi observer. No hooks, tools, prompts or policy mutations.
export default function (cmd) {
  // Use Command Code's managed clock for heartbeats and close snapshots on session end.
  const reporter = createReporter("commandcode", false)
  cmd.clock.every(15000, reporter.heartbeat)
  cmd.hooks({ onSessionEnd: () => reporter.close() })
  // Track current session ID, latched terminal outcome, and nested user-interaction depth.
  let sessionId
  let terminal
  let waiting = 0
  // Map run execution and user-interaction events into working/waiting phases.
  cmd.on("run_start", (event) => {
    sessionId = event.sessionId
    terminal = undefined
    waiting = 0
    reporter.report(sessionId, "working")
  })
  cmd.on("interaction_requested", () => {
    waiting++
    reporter.report(sessionId, "waiting")
  })
  cmd.on("interaction_resolved", () => {
    waiting = Math.max(0, waiting - 1)
    if (!terminal) reporter.report(sessionId, waiting ? "waiting" : "working")
  })
  // Latch explicit interrupts/errors, translate run_end stop reasons, and close on shutdown.
  cmd.on("interrupted", () => { terminal = "interrupted"; reporter.report(sessionId, terminal) })
  cmd.on("run_error", () => { terminal = "error"; reporter.report(sessionId, terminal) })
  cmd.on("run_end", (event) => {
    const reason = event.result?.stopReason
    terminal ||= reason === "interrupted" ? "interrupted" : reason === "run_error" ? "error" :
      reason === "permission_denied" || reason === "max_turns" || reason === "terminate" ? "interrupted" : "ready"
    reporter.report(sessionId, terminal)
  })
  cmd.on("session_shutdown", () => { reporter.close(); sessionId = undefined })
  // Mod timers are disposed by the host on reload; the reader also checks the
  // owner process and expires a stale snapshot.
}
