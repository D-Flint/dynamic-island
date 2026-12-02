// Qt Quick test suite for NotificationState ingestion, priority preemption, grouping, history sync, and expiry.
import QtQuick
import QtTest
import "../.." as Island

TestCase {
  id: test
  name: "NotificationState"
  width: 300; height: 200; visible: true; when: windowShown

  property double fakeNowMs: 1700000000000
  property var historyReply: ({ ran: false, output: "" })
  property var openedKeys: []
  property var state: null

  // Factory creating NotificationState with controllable clockNow and mock IPC history/open hooks.
  Component {
    id: stateComponent
    Island.NotificationState {
      enabled: true
      historyEnabled: false
      transientBlocked: false
      clockNow: function() { return test.fakeNowMs }
      ipc: ({
        islandHistory: function() { return test.historyReply },
        openFromIsland: function(key) { test.openedKeys = test.openedKeys.concat([key]) }
      })
    }
  }

  SignalSpy { id: persistentSpy; target: test.state; signalName: "persistentRequested" }

  // Reset clock, mock IPC responses, and NotificationState instance before each test.
  function init() {
    test.fakeNowMs = 1700000000000
    test.historyReply = { ran: false, output: "" }
    test.openedKeys = []
    state = stateComponent.createObject(test)
    verify(state !== null)
    tryVerify(function() { return state.readStateReady }, 3000)
    persistentSpy.clear()
  }

  // Destroy NotificationState cleanly between tests.
  function cleanup() {
    if (state) {
      state.destroy()
      state = null
    }
  }

  // Verify priority/urgency normalization, bidi/control sanitization, length clamping, and invalid input guards.
  function test_normalization_priorities_and_gates() {
    const now = test.fakeNowMs / 1000
    const severities = ["silent", "informational", "important", "action", "critical"]
    for (let i = 0; i < severities.length; i++) {
      verify(state.ingest({ key: "sev-" + i, app: "App", summary: "S" + i, priority: severities[i], ts: now + i }))
      const row = state.queue.find(n => n.key === "sev-" + i)
      compare(row.silent, severities[i] === "silent")
      compare(row.persistent, severities[i] === "action" || severities[i] === "critical")
      compare(row.duration, [0, 3000, 4000, 8000, 8000][i])
    }
    state.dismissActive(false)
    verify(!state.transientActive)

    // Urgency mapping: sender actions alone never imply required action.
    verify(state.ingest({ key: "u-imp", urgency: 2, actions: [{ id: "approve" }], ts: now + 10 }))
    compare(state.queue[0].priority, "important")
    verify(state.ingest({ key: "u-act", urgency: 2, actionRequired: true, ts: now + 11 }))
    compare(state.queue[0].priority, "action")
    verify(state.ingest({ key: "u-crit", urgency: 2, critical: true, ts: now + 12 }))
    compare(state.queue[0].priority, "critical")
    verify(state.ingest({ key: "u-sil", urgency: 0, ts: now + 13 }))
    compare(state.queue[0].silent, true)
    // Silent notices queue for history without displacing the active preview.
    compare(state.transientKey, "u-crit")
    state.dismissActive(false)
    state.dismissActive(false)
    state.dismissActive(false)

    // Control/bidi sanitization and length clamping.
    verify(state.ingest({ key: "k\u202eX", summary: "a\n" + "x".repeat(600), count: 10000, ts: now + 20 }))
    compare(state.queue[0].key, "k X")
    compare(state.queue[0].summary.length, 500)
    verify(!state.queue[0].summary.includes("\n"))
    compare(state.queue[0].count, 99)

    // Invalid JSON, missing key, and disabled state do not mutate queue.
    const countBefore = state.queue.length
    verify(!state.ingest("{bad json"))
    verify(!state.ingest({ summary: "missing key" }))
    state.enabled = false
    verify(!state.ingest({ key: "disabled", summary: "ignored", ts: now + 21 }))
    compare(state.queue.length, countBefore)
  }

  // Verify 40-row queue cap, timestamp sorting, stale pruning, and in-place key replacement.
  function test_queue_bounds_replacement_and_pruning() {
    const now = test.fakeNowMs / 1000
    verify(state.ingest({ key: "stale", summary: "Old", ts: now - 86401 }))
    compare(state.queue.length, 1)

    for (let i = 0; i < 45; i++) {
      verify(state.ingest({ key: "notice-" + i, summary: "Notice " + i, ts: now + i }))
    }
    compare(state.queue.length, 40)
    compare(state.queue[0].key, "notice-44")
    compare(state.queue[state.queue.length - 1].key, "notice-5")
    verify(!state.queue.some(n => n.key === "stale"))
    for (let i = 1; i < state.queue.length; i++) {
      verify(state.queue[i - 1].ts >= state.queue[i].ts)
    }

    // Replacing an existing key updates text/priority while preserving read/ack flags and count.
    verify(state.acknowledgeOrMarkRead("notice-44"))
    verify(state.ingest({ key: "notice-44", summary: "Replacement", critical: true, ts: now + 50 }))
    compare(state.queue.filter(n => n.key === "notice-44").length, 1)
    compare(state.queue[0].summary, "Replacement")
    compare(state.queue[0].priority, "critical")
    compare(state.queue[0].read, true)
    compare(state.queue[0].acknowledged, false)
  }

  // Verify notifications sharing a groupKey within 4 seconds merge and increment count up to 99.
  function test_four_second_live_grouping() {
    const now = test.fakeNowMs / 1000
    verify(state.ingest({ key: "g1", app: "Build", groupKey: "build", summary: "One", ts: now }))
    compare(state.transientKey, "g1")
    compare(state.activeNotice.count, 1)

    // Arrival within 4 seconds increments count and replaces preview without queueing g1.
    verify(state.ingest({ key: "g2", app: "Build", groupKey: "build", summary: "Two", ts: now + 3 }))
    compare(state.transientKey, "g2")
    compare(state.activeNotice.count, 2)
    verify(state.dismissActive(false))
    verify(!state.transientActive)

    // Arrival outside 4-second window starts a fresh count.
    verify(state.ingest({ key: "g3", app: "Build", groupKey: "build", summary: "Later", ts: now + 10 }))
    compare(state.activeNotice.count, 1)

    // Count is clamped at 99 across grouped arrivals.
    verify(state.ingest({ key: "g4", app: "Clamp", groupKey: "clamp", summary: "Max", count: 99, ts: now + 20 }))
    verify(state.ingest({ key: "g5", app: "Clamp", groupKey: "clamp", summary: "Overflow", ts: now + 22 }))
    compare(state.activeNotice.count, 99)
  }

  // Verify priority preemption order, pending queue promotion, and read vs acknowledge transitions.
  function test_priority_preemption_pending_order_and_acknowledge() {
    const now = test.fakeNowMs / 1000
    state.transientBlocked = true

    verify(state.ingest({ key: "info1", app: "A", summary: "Info 1", urgency: 1, ts: now }))
    compare(state.transientKey, "info1")

    // Higher priority preempts and queues info1.
    verify(state.ingest({ key: "imp", app: "A", summary: "Important", urgency: 2, ts: now + 5 }))
    compare(state.transientKey, "imp")

    // Lower priority queues without preempting imp.
    verify(state.ingest({ key: "info2", app: "B", summary: "Info 2", urgency: 1, ts: now + 10 }))
    compare(state.transientKey, "imp")

    // Action and critical preempt imp and emit persistentRequested; critical outranks action.
    verify(state.ingest({ key: "act", app: "D", summary: "Action", actionRequired: true, ts: now + 15 }))
    compare(state.transientKey, "act")
    compare(persistentSpy.count, 1)
    compare(persistentSpy.signalArguments[0][0], "act")

    verify(state.ingest({ key: "crit", app: "C", summary: "Critical", critical: true, ts: now + 20 }))
    compare(state.transientKey, "crit")
    compare(persistentSpy.count, 2)
    compare(persistentSpy.signalArguments[1][0], "crit")

    // Non-active informational markRead leaves active notice intact.
    verify(state.acknowledgeOrMarkRead("info2"))
    compare(state.transientKey, "crit")
    verify(state.queue.find(n => n.key === "info2").read)
    verify(!state.queue.find(n => n.key === "info2").acknowledged)
    verify(!state.acknowledgeOrMarkRead("missing-key"))

    // Active persistent acknowledgeOrMarkRead sets read+acknowledged and promotes highest pending (act).
    verify(state.acknowledgeOrMarkRead("crit"))
    verify(state.queue.find(n => n.key === "crit").read)
    verify(state.queue.find(n => n.key === "crit").acknowledged)
    compare(state.transientKey, "act")

    // dismissActive(true) acknowledges active persistent notice and promotes imp ahead of info1/info2.
    verify(state.dismissActive(true))
    verify(state.queue.find(n => n.key === "act").acknowledged)
    compare(state.transientKey, "imp")

    verify(state.dismissActive(false))
    verify(state.transientActive)
  }

  // Verify identical live re-deliveries are suppressed while changed content or restored history previews once.
  function test_duplicate_live_presentation_suppression() {
    const now = test.fakeNowMs / 1000
    verify(state.ingest({ key: "dup", app: "Build", summary: "Same", detail: "Body", ts: now }))
    verify(state.transientActive)
    verify(state.dismissActive(false))
    verify(!state.transientActive)

    // Identical live re-delivery is suppressed.
    verify(state.ingest({ key: "dup", app: "Build", summary: "Same", detail: "Body", ts: now + 1 }))
    verify(!state.transientActive)

    // Changed summary or detail presents again.
    verify(state.ingest({ key: "dup", app: "Build", summary: "Changed", detail: "Body", ts: now + 2 }))
    verify(state.transientActive)
    verify(state.dismissActive(false))

    // A row restored from history first has never been presented live, so its first live delivery previews once.
    test.historyReply = {
      ran: true,
      output: JSON.stringify({
        quiet: false,
        rows: [{ key: "held", app: "Mail", summary: "Held", detail: "Preview", urgency: 1, ts: now + 3 }]
      })
    }
    state.historyEnabled = true
    state.syncHistory()
    state.historyEnabled = false
    verify(state.queue.some(n => n.key === "held"))
    verify(!state.transientActive)

    verify(state.ingest({ key: "held", app: "Mail", summary: "Held", detail: "Preview", urgency: 1, ts: now + 3 }))
    verify(state.transientActive)
    compare(state.transientKey, "held")
    verify(state.dismissActive(false))

    verify(state.ingest({ key: "held", app: "Mail", summary: "Held", detail: "Preview", urgency: 1, ts: now + 4 }))
    verify(!state.transientActive)
  }

  // Verify active agent-detail suppression matches exact provider+sessionId without suppressing by app name.
  function test_agent_detail_suppression() {
    const now = test.fakeNowMs / 1000
    state.suppressedAgentKey = "codex\0sess-1"

    // Exact provider + sessionId match suppresses live preview while retaining the row in history.
    verify(state.ingest({ key: "ag1", app: "Codex", summary: "Turn done", provider: "codex", sessionId: "sess-1", ts: now }))
    verify(state.queue.some(n => n.key === "ag1"))
    verify(!state.transientActive)

    // Different session previews normally.
    verify(state.ingest({ key: "ag2", app: "Codex", summary: "Other session", provider: "codex", sessionId: "sess-2", ts: now + 1 }))
    verify(state.transientActive)
    compare(state.transientKey, "ag2")
    verify(state.dismissActive(false))

    // Matching app name without exact provider/sessionId metadata is never suppressed.
    verify(state.ingest({ key: "ag3", app: "codex", summary: "No metadata", ts: now + 2 }))
    verify(state.transientActive)
    compare(state.transientKey, "ag3")
  }

  // Verify transientBlocked and enabled=false pause the auto-dismiss timer without losing remaining time.
  function test_transient_pause_and_resume() {
    const now = test.fakeNowMs / 1000
    verify(state.ingest({ key: "timed", app: "Timer", summary: "Short notice", urgency: 1, ts: now }))
    verify(state.transientActive)
    verify(state.transientTimerRunning)

    // Blocking pauses countdown so elapsed wall time does not expire the preview.
    wait(150)
    test.fakeNowMs += 150
    state.transientBlocked = true
    verify(!state.transientTimerRunning)
    test.fakeNowMs += 5000
    wait(250)
    verify(state.transientActive)

    // Disabling also pauses; re-enabling + unblocking resumes and lets the timer finish.
    state.transientBlocked = false
    verify(state.transientTimerRunning)
    state.enabled = false
    verify(!state.transientTimerRunning)
    state.enabled = true
    verify(state.transientTimerRunning)

    tryCompare(state, "transientActive", false, 4500)
    compare(state.transientKey, "")
  }

  // Verify daemon history reconciliation, openFromIsland delegation, and startup retry timer behavior.
  function test_history_reconciliation_ipc_and_startup_retry() {
    const now = test.fakeNowMs / 1000
    // Local transient preview survives daemon history reconciliation.
    verify(state.ingest({ key: "local-tr", app: "OSD", summary: "Volume", transient: true, ts: now + 10 }))
    verify(state.dismissActive(false))

    test.historyReply = {
      ran: true,
      output: JSON.stringify({
        quiet: true,
        rows: [
          { key: "latest", app: "Build", summary: "New history", ts: now - 1 },
          { key: "latest", app: "Build", summary: "Stale duplicate", ts: now - 2 },
          { key: "older", app: "Build", summary: "Previous history", ts: now - 3 },
          { key: "expired", app: "Build", summary: "Expired", ts: now - 86400 }
        ]
      })
    }
    state.historyEnabled = true
    state.syncHistory()

    compare(state.quiet, true)
    verify(!state.transientActive)
    compare(state.queue.map(n => n.key), ["local-tr", "latest", "older"])
    compare(state.queue[1].summary, "New history")
    compare(state.queue[1].count, 2)

    // Identical daemon payload preserves queue identity.
    const snapshotRef = state.queue
    state.syncHistory()
    verify(state.queue === snapshotRef)

    // Newer local update survives an older daemon replay.
    verify(state.ingest({ key: "latest", app: "Build", summary: "Newer live", ts: now + 1 }))
    verify(state.dismissActive(false))
    test.historyReply = {
      ran: true,
      output: JSON.stringify({
        quiet: true,
        rows: [{ key: "latest", app: "Build", summary: "Daemon older", ts: now - 1 }]
      })
    }
    state.syncHistory()
    compare(state.queue.find(n => n.key === "latest").summary, "Newer live")

    // open() marks read and delegates to ipc.openFromIsland; empty key returns false.
    verify(!state.open(""))
    verify(state.open("older"))
    verify(state.queue.find(n => n.key === "older").read)
    compare(test.openedKeys, ["older"])

    // Startup retry timer reconciles once daemon IPC becomes ready.
    state.destroy()
    test.historyReply = { ran: false, output: "" }
    state = stateComponent.createObject(test, { historyEnabled: true, startupRetryInterval: 50 })
    tryVerify(function() { return state.readStateReady }, 3000)
    compare(state.queue.length, 0)
    test.historyReply = {
      ran: true,
      output: JSON.stringify({ quiet: false, rows: [{ key: "retry-1", app: "App", summary: "Arrived late", ts: now }] })
    }
    tryVerify(function() { return state.queue.length === 1 }, 2000)
    compare(state.queue[0].key, "retry-1")
    verify(!state.transientActive)
  }

  // Verify read/ack edits before disk FileView load merge cleanly once persisted read-state arrives.
  function test_startup_read_state_load_and_dirty_race() {
    const now = test.fakeNowMs / 1000
    const file = findChild(state, "testFile")
    verify(file !== null)

    // Simulate startup before FileView finishes reading disk state.
    state.readStateReady = false
    verify(state.ingest({ key: "k1", app: "App", summary: "Urgent", critical: true, ts: now }))
    verify(state.ingest({ key: "k2", app: "App", summary: "Unread", urgency: 1, ts: now - 1 }))
    verify(state.dismissActive(false))
    verify(state.dismissActive(false))

    // User acknowledges k1 before the old read-state file arrives; disk is not overwritten yet.
    verify(state.acknowledgeOrMarkRead("k1"))
    compare(file.content, "")
    verify(!state.readStateReady)

    // Disk file loads with k2 read and an older key; both survive alongside dirty k1.
    file.content = JSON.stringify({
      k2: { read: true, acknowledged: false },
      oldKey: { read: true, acknowledged: true }
    })
    file.loaded()
    verify(state.readStateReady)
    verify(state.queue.find(n => n.key === "k1").read)
    verify(state.queue.find(n => n.key === "k1").acknowledged)
    verify(state.queue.find(n => n.key === "k2").read)
    const persisted = JSON.parse(file.content)
    compare(persisted.k1.acknowledged, true)
    compare(persisted.k2.read, true)
    compare(persisted.oldKey.acknowledged, true)

    // Transient rows never write into read-state storage; malformed JSON fails open cleanly.
    verify(state.ingest({ key: "tr1", app: "OSD", summary: "Transient", transient: true, ts: now + 5 }))
    verify(state.dismissActive(false))
    state.markAllRead()
    verify(!JSON.parse(file.content).hasOwnProperty("tr1"))

    state.readStateReady = false
    file.content = "{bad json"
    file.loaded()
    verify(state.readStateReady)
  }

  // Verify 24-hour retention expiry timer fires on cutoff and handles backward wall-clock jumps safely.
  function test_twenty_four_hour_expiry_scheduling() {
    const now = test.fakeNowMs / 1000
    state.historyEnabled = true
    // Schedule an active notice 60ms before its 24h retention cutoff.
    verify(state.ingest({ key: "expiring", app: "App", summary: "Almost expired", urgency: 1, ts: now - 86400 + 0.06 }))
    verify(state.transientActive)

    test.fakeNowMs += 120
    tryVerify(function() { return state.queue.length === 0 }, 2000)
    verify(!state.transientActive)
    compare(state.transientKey, "")

    // Backward wall-clock jump must reschedule without dropping fresh rows.
    const currentNow = test.fakeNowMs / 1000
    verify(state.ingest({ key: "fresh", app: "App", summary: "Fresh", urgency: 1, ts: currentNow }))
    verify(state.dismissActive(false))
    test.fakeNowMs -= 60000
    state.syncHistory()
    state.scheduleExpiry()
    compare(state.queue.length, 1)
    compare(state.queue[0].key, "fresh")
  }
}
