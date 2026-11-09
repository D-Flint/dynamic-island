// Metadata only. Synchronous atomic writes preserve lifecycle event order and
// finish before a headless harness exits; all failures stay outside the agent loop.
import { mkdirSync, writeFileSync, renameSync, unlinkSync } from "node:fs"
import { createHash, randomUUID } from "node:crypto"
import { homedir } from "node:os"
import { join } from "node:path"

export function createReporter(provider, automaticHeartbeat = true) {
  const directory = join(process.env.XDG_STATE_HOME || join(homedir(), ".local/state"), "omarchy/island-agents")
  const sessions = new Map()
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
  function report(sessionId, phase) {
    if (typeof sessionId !== "string" || !sessionId || sessionId.length > 256) return
    const old = sessions.get(sessionId)
    const record = { provider, sessionId, phase, title: "", ownerPid: process.pid,
      ttl: 90, changedAt: old?.phase === phase ? old.changedAt : Date.now() / 1000 }
    sessions.set(sessionId, record)
    write(record)
  }
  function heartbeat() {
    for (const record of sessions.values()) {
      if (record.phase === "working" || record.phase === "waiting") write(record)
    }
  }
  function close() {
    clearInterval(timer)
    for (const id of sessions.keys()) report(id, "offline")
    sessions.clear()
  }
  const timer = automaticHeartbeat ? setInterval(heartbeat, 15000) : undefined
  timer?.unref()
  return { report, heartbeat, close }
}
