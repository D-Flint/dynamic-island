// Shared Node.js status reporter for Dynamic Island JS/TS harness adapters.
// Metadata only. Synchronous atomic writes preserve lifecycle event order and
// finish before a headless harness exits; all failures stay outside the agent loop.
import { mkdirSync, writeFileSync, renameSync, unlinkSync } from "node:fs"
import { createHash, randomUUID } from "node:crypto"
import { homedir } from "node:os"
import { join } from "node:path"

// Create a per-provider reporter that publishes hashed session snapshots and optional heartbeats.
export function createReporter(provider, automaticHeartbeat = true) {
  const directory = join(process.env.XDG_STATE_HOME || join(homedir(), ".local/state"), "omarchy/island-agents")
  const sessions = new Map()
  // Atomically write one session snapshot using a temporary file and restrictive permissions.
  function write(record) {
    let temporary
    try {
      mkdirSync(directory, { recursive: true, mode: 0o700 })
      const key = createHash("sha256").update(provider + "\0" + record.sessionId).digest("hex")
      temporary = join(directory, ".status-" + randomUUID())
      writeFileSync(temporary, JSON.stringify({ ...record, updatedAt: Date.now() / 1000 }), { mode: 0o600 })
      renameSync(temporary, join(directory, key + ".json"))
    } catch {
      try { if (temporary) unlinkSync(temporary) } catch {}
    }
  }
  // Record a phase update for sessionId, preserving changedAt when the phase is unchanged.
  function report(sessionId, phase) {
    if (typeof sessionId !== "string" || !sessionId || sessionId.length > 256) return
    const old = sessions.get(sessionId)
    const record = { provider, sessionId, phase, title: "", ownerPid: process.pid,
      ttl: 90, changedAt: old?.phase === phase ? old.changedAt : Date.now() / 1000 }
    sessions.set(sessionId, record)
    write(record)
  }
  // Refresh updatedAt for all active non-offline sessions so they stay within their TTL.
  function heartbeat() {
    for (const record of sessions.values()) {
      if (record.phase !== "offline") write(record)
    }
  }
  // Stop the background heartbeat timer and publish offline status for all tracked sessions.
  function close() {
    clearInterval(timer)
    for (const id of sessions.keys()) report(id, "offline")
    sessions.clear()
  }
  const timer = automaticHeartbeat ? setInterval(heartbeat, 15000) : undefined
  timer?.unref()
  return { report, heartbeat, close }
}
