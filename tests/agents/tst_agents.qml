// Qt Quick test suite for AgentView session listing, quota display, focus, and detail transitions.
import QtQuick
import QtTest
import "../.." as Island
import "../../IslandModel.js" as Model

TestCase {
  id: test
  name: "AgentView"
  width: 540; height: 1100
  when: windowShown
  visible: true
  property var snapshots: []
  // Synthetic hub stub supplying projection bindings, translation keys, and selection callbacks.
  QtObject {
    id: hub
    property date clock: new Date()
    readonly property double capacityNow: clock.getTime()
    readonly property var agentProjection: Model.agentProjection(test.snapshots, effectiveFollowedAgentKey)
    readonly property double agentCapacityCutoff: agentProjection.cutoffAt(capacityNow)
    readonly property var agentCluster: agentProjection.clusterAt(agentCapacityCutoff)
    property string effectiveFollowedAgentKey: ""
    property string selectedAgentKey: ""
    property string effectiveAgentKey: selectedAgentKey
    property string agentsView: "list"
    property bool motionEnabled: false
    property color accent: "#6EE7B7"
    property color ink: "#FFFFFF"
    property color mutedInk: "#A1A1AA"
    function followAgent(provider, session) { effectiveFollowedAgentKey = provider + "\0" + session }
    function followAutomatically() { effectiveFollowedAgentKey = "" }
    function tr(key) {
      const args = ["agentsDisconnected", "providerSessions", "agentsLive", "telemetrySource", "capacityShared", "agentTool", "agentModel", "agentProject", "respondInProvider", "quotaSource", "quotaUsed", "quotaRemaining", "quotaAllowance", "quotaReportedAt", "quotaResetMinutes", "quotaResetHours", "quotaResetDays", "agentAttention"]
      return args.indexOf(key) >= 0 ? key + " %1" : key
    }
    function revealFocus(item) {}
    function selectAgent(provider, session) { selectedAgentKey = provider + "\0" + session; agentsView = "detail"; view.focusDetail() }
  }
  SignalSpy { id: clusterChanges; target: hub; signalName: "agentClusterChanged" }
  // Host scene sizing the AgentView inside a dark background container.
  Rectangle {
    id: scene
    width: 500; height: view.implicitHeight + 32; color: "#08090B"
    Island.AgentView { id: view; hub: hub; x: 16; y: 16; width: parent.width - 32 }
  }
  // Helper accessors and fixture factory for synthetic agent snapshots.
  function child(name) { return findChild(view, name) }
  function live(phase, metadata) { return {provider: "fixture", providerLabel: "Fixture", sessionId: "one", phase: phase, metadata: metadata || {}, source: "Synthetic fixture", timeline: [{phase: phase, at: 1794227400}]} }
  // Reset view, hub selection, clock, and pointer position before each test case.
  function init() {
    mouseMove(test, test.width - 1, test.height - 1)
    test.forceActiveFocus()
    view.visible = true; view.historyOpen = false; view.focusedRowKey = ""; hub.effectiveFollowedAgentKey = ""
    hub.selectedAgentKey = ""; hub.agentsView = "list"; hub.motionEnabled = false
    hub.clock = new Date()
    snapshots = [live("working", {action: "Running tests", activity: "executing"})]
    wait(0)
    child("agentSessions").contentY = 0
    waitForRendering(view)
  }
  // Verify remaining quota percentages, awaiting/unavailable labels, and meter fill width.
  function test_remaining_quota_labels() {
    compare(view.limitValues({usedPercent: 4}), "quotaRemaining 96")
    compare(view.overviewValue({usedPercent: 4}), "quotaRemaining 96")
    compare(view.overviewValue({remainingPercent: 0}), "quotaRemaining 0")
    compare(view.limitValues({usedPercent: 0, remainingPercent: 100}), "quotaRemaining 100")
    compare(view.overviewValue({status: "awaiting", usedPercent: 4}), "quotaAwaiting")
    compare(view.overviewValue({}), "quotaValueUnavailable")
    snapshots = [live("ready", {limits: [{window: "5h", source: "Fixture", usedPercent: 4}]})]
    wait(0)
    const meter = child("remainingQuotaMeter")
    verify(!!meter)
    compare(meter.width, meter.parent.width * 0.96)
  }
  // Verify capacity clock ticks update countdown labels without re-emitting clusters until reset boundaries.
  function test_capacity_clock_only_publishes_at_resets() {
    const resetAt = "2026-11-11T13:00:00Z"
    const deadline = Date.parse(resetAt)
    hub.clock = new Date(deadline - 120000)
    snapshots = [live("working", {limits: [{window: "5h", source: "Fixture", usedPercent: 40, resetAt: resetAt}]})]
    wait(0)
    const rows = hub.agentCluster.agents
    const delegate = child("agentRow-one")
    const report = hub.agentCluster.capacities[0].windows[0]
    clusterChanges.clear()

    // Countdown text advances independently of any session or quota publication.
    compare(view.resetText(report), "quotaResetMinutes 2")
    hub.clock = new Date(deadline - 60000)
    compare(view.resetText(report), "quotaResetMinutes 1")
    compare(clusterChanges.count, 0)

    // Crossing the reset deadline marks the window awaiting while keeping row delegates intact.
    hub.clock = new Date(deadline)
    compare(hub.agentCluster.capacities[0].windows[0].status, "awaiting")
    compare(view.resetText(hub.agentCluster.capacities[0].windows[0]), "quotaResetPassed")
    compare(clusterChanges.count, 1)
    verify(hub.agentCluster.agents === rows)
    compare(child("agentRow-one"), delegate)

    // Stepping past or back across the deadline only publishes on actual status transitions.
    hub.clock = new Date(deadline + 1000)
    compare(clusterChanges.count, 1)
    hub.clock = new Date(deadline - 1000)
    compare(hub.agentCluster.capacities[0].windows[0].status, "available")
    compare(clusterChanges.count, 2)
    verify(hub.agentCluster.capacities[0].windows[0] === report)

    // A newer report and reset replace the projection even if the wall clock
    // hasn't ticked since the earlier window expired.
    // Crossing the reset deadline marks the window awaiting while keeping row delegates intact.
    hub.clock = new Date(deadline)
    snapshots = [live("working", {limits: [{window: "5h", source: "Fixture", usedPercent: 5, resetAt: "2026-11-11T18:00:00Z"}]})]
    compare(hub.agentCluster.capacities[0].windows[0].status, "available")
    compare(view.overviewValue(hub.agentCluster.capacities[0].windows[0]), "quotaRemaining 95")
  }
  // Verify keyboard navigation into detail view preserves selection across snapshot updates and returns to list.
  function test_keyboard_selection_and_stability() {
    const row = child("agentRow-one")
    row.forceActiveFocus(); keyClick(Qt.Key_Return)
    compare(hub.agentsView, "detail"); compare(view.detail.sessionId, "one")
    snapshots = [live("ready"), {provider: "other", sessionId: "two", phase: "waiting"}]
    compare(view.detail.sessionId, "one"); compare(view.detail.phase, "ready")
    child("agentsBack").forceActiveFocus(); keyClick(Qt.Key_Space)
    compare(hub.agentsView, "list"); compare(hub.selectedAgentKey, "fixture\0one")
  }
  // Verify detail view handles missing sessions and offline snapshots without showing stale action or quota data.
  function test_exact_missing_and_expired_selection() {
    hub.selectAgent("fixture", "one")
    snapshots = [{provider: "other", sessionId: "two", phase: "working"}]
    compare(view.detail.sessionId, "one"); verify(view.detail.missing)
    compare(child("agentDisconnected").visible, true)
    compare(child("agentAction").visible, false)
    snapshots = [live("offline", {action: "stale", limits: [{window: "5h", source: "old", usedPercent: 50}]})]
    compare(hub.agentCluster.total, 0); compare(view.detail.action, "")
    compare(view.detail.quota.status, "unavailable")
  }
  // Verify HTML-like action text stays plain text and non-5h quota windows render with distinct titles.
  function test_plain_text_and_window_separation() {
    snapshots = [live("waiting", {action: "<img src='https://invalid'>", model: "Reported model", project: "Fixture", tool: "tests", limits: [
      {window: "weekly", source: "Provider weekly", usedPercent: 72},
      {source: "Unknown window", remainingPercent: 22}
    ]})]
    hub.selectAgent("fixture", "one")
    compare(child("agentAction").textFormat, Text.PlainText)
    compare(child("agentAction").text, "<img src='https://invalid'>")
    compare(child("sharedCapacitySummary").visible, true)
    verify(!findChild(view, "fiveHourUnavailable"))
    compare(view.limitTitle(view.detail.limits[0]), "quotaWeekly")
    compare(view.limitTitle(view.detail.limits[1]), "quotaUnspecified")
    verify(!findChild(view, "approve")); verify(!findChild(view, "cancel"))
  }
  // Standalone AgentIcon fixture and test verifying activity ring rotation under motion and visibility toggles.
  Island.AgentIcon { id: icon; phase: "working"; activity: "executing"; motion: true }
  function test_state_motion_and_reduced_motion() {
    icon.visible = true; icon.phase = "working"; icon.activity = "executing"; icon.motion = true
    const ring = findChild(icon, "activityRing")
    compare(icon.rotating, true); verify(ring.visible)
    tryVerify(() => ring.rotation > 15, 1000)
    icon.motion = false; compare(icon.rotating, false); compare(ring.rotation, 0); verify(ring.visible)
    icon.motion = true; icon.activity = "thinking"; compare(icon.rotating, true)
    icon.activity = ""; compare(icon.rotating, true)
    icon.phase = "waiting"; compare(icon.rotating, false); compare(ring.visible, false); compare(ring.rotation, 0)
    icon.phase = "error"; compare(icon.rotating, false)
    icon.phase = "ready"; wait(250); compare(icon.rotating, false)
    icon.phase = "working"; icon.visible = false
    compare(icon.rotating, false); compare(ring.rotation, 0)
    icon.visible = true; compare(icon.rotating, true)
    icon.phase = "ready"
  }
  // Verify session row status icon tracks hub.motionEnabled and preserves compact row height.
  function test_session_status_motion() {
    hub.motionEnabled = true
    snapshots = [live("working", {activity: "executing"})]
    waitForRendering(view)
    const status = child("agentStatus-one")
    verify(status.rotating)
    hub.motionEnabled = false
    verify(!status.rotating)
    snapshots = [live("ready")]
    compare(child("agentRow-one").height, 44)
  }
  // Verify oversized metadata truncates cleanly within narrow view widths without clipping header controls.
  function test_long_metadata_and_narrow_layout() {
    snapshots = [live("working", {action: "Long action ".repeat(40), project: "<b>".repeat(100), model: "M".repeat(300), tool: "tool ".repeat(40)})]
    hub.selectAgent("fixture", "one")
    view.width = 285; wait(0)
    verify(child("agentAction").width <= view.width)
    verify(child("agentAction").lineCount <= 3)
    verify(child("agentsBack").x + child("agentsBack").width <= view.width)
    view.width = 468
  }
  // Verify inspecting a secondary agent leaves followed primary intact until explicitly switched or reset.
  function test_inspection_and_explicit_following() {
    snapshots = [live("working"), {provider: "other", sessionId: "two", phase: "ready"}]
    hub.followAgent("fixture", "one")
    view.inspect(hub.agentCluster.agents[1], false)
    compare(view.detail.sessionId, "two"); compare(hub.agentCluster.primary.sessionId, "one")
    child("followSession").forceActiveFocus(); keyClick(Qt.Key_Space)
    compare(hub.agentCluster.primary.sessionId, "two")
    snapshots = [live("waiting")]
    compare(view.detail.sessionId, "two"); verify(view.detail.missing)
    compare(hub.agentCluster.primary.sessionId, "two"); verify(hub.agentCluster.primary.missing)
    hub.followAutomatically(); compare(hub.agentCluster.primary.sessionId, "one")
    compare(view.detail.sessionId, "two")
  }
  // Verify focused list rows retain delegate identity, focus, and scroll position across updates and detail round-trips.
  function test_scroll_focus_and_deferred_ordering() {
    let many = []
    for (let i = 0; i < 12; i++) many.push({provider: "fixture", sessionId: "s" + String(i).padStart(2, "0"), phase: "ready", metadata: {name: "Duplicate"}})
    snapshots = many; waitForRendering(view)
    const row = child("agentRow-s06")
    row.forceActiveFocus(); waitForRendering(view)
    const list = child("agentSessions")
    const scroll = list.contentY
    const position = row.y
    // Reordering phase updates must not displace focus or scroll offset, and detail round-trip restores focus.
    many = many.map((r, i) => Object.assign({}, r, {phase: i === 6 ? "waiting" : "working"}))
    snapshots = many; wait(0)
    compare(child("agentRow-s06"), row); verify(row.activeFocus)
    compare(list.contentY, scroll); compare(row.y, position); compare(row.modelData.phase, "waiting")
    keyClick(Qt.Key_Return); compare(view.detail.sessionId, "s06")
    child("agentsBack").forceActiveFocus(); keyClick(Qt.Key_Return); wait(0)
    compare(child("agentRow-s06"), row); verify(row.activeFocus); compare(list.contentY, scroll)
    keyClick(Qt.Key_Tab); wait(0); verify(!row.activeFocus)
  }
  // Verify detail-view capacity link, Escape, and Backspace return to list with appropriate focus restoration.
  function test_capacity_link_and_escape() {
    snapshots = [live("working", {limits: [{window: "5h", source: "Fixture", usedPercent: 40}]})]
    view.inspect(hub.agentCluster.agents[0], false)
    child("showProviderCapacity").forceActiveFocus(); keyClick(Qt.Key_Return); wait(0)
    compare(hub.agentsView, "list"); verify(child("capacity-fixture").activeFocus)
    view.inspect(hub.agentCluster.agents[0], false)
    child("agentsBack").forceActiveFocus(); keyClick(Qt.Key_Escape); wait(0)
    compare(hub.agentsView, "list"); verify(child("agentRow-one").activeFocus)
    view.inspect(hub.agentCluster.agents[0], false)
    keyClick(Qt.Key_Backspace); compare(hub.agentsView, "list")
  }
  // Verify pointer reveal transitions and safe settlement when interrupted by collapse, motion disable, or hiding.
  function test_pointer_reveal_and_interruption() {
    hub.motionEnabled = true
    mouseClick(child("agentRow-one"), 20, 20)
    compare(hub.agentsView, "detail"); compare(view.detail.sessionId, "one")
    verify(view.opacity >= 0.7)
    view.returnToList(true, ""); view.inspect(hub.agentCluster.agents[0], true)
    tryCompare(view, "opacity", 1)
    view.returnToList(false, ""); compare(view.opacity, 1)
    view.inspect(hub.agentCluster.agents[0], true)
    hub.motionEnabled = false; compare(view.opacity, 1)
    hub.motionEnabled = true; view.returnToList(true, "")
    view.visible = false; compare(view.opacity, 1)
    view.visible = true; hub.motionEnabled = false
  }
  // Verify empty cluster layout, legacy capacity focus stability, and cancelled pointer activation guard.
  function test_zero_sessions_and_legacy_capacity_focus() {
    snapshots = []; wait(0)
    compare(hub.agentCluster.total, 0); compare(hub.agentCluster.capacities.length, 0)
    tryCompare(child("agentSessions"), "contentHeight", 0)
    snapshots = [live("ready", {limits: [{window: "5h", source: "Legacy", remainingPercent: 22}]})]
    wait(0)
    const provider = child("capacity-fixture")
    provider.forceActiveFocus()
    snapshots = [live("working", {limits: [{window: "5h", source: "Legacy", remainingPercent: 21}]})]
    wait(0)
    compare(child("capacity-fixture"), provider); verify(provider.activeFocus)
    compare(hub.agentCluster.capacities[0].windows[0].observedAt, "")
    view.inspect(hub.agentCluster.agents[0], true)
    hub.motionEnabled = true
    const back = child("agentsBack")
    back.pointerActivation = true  // a cancelled pointer activation must not affect keys
    back.forceActiveFocus(); keyClick(Qt.Key_Space)
    compare(hub.agentsView, "list"); compare(view.opacity, 1)
  }
  // Verify hovering a list row freezes reordering until the pointer exits the list.
  function test_pointer_keeps_rows_still_until_list_exit() {
    snapshots = [live("working"), {provider: "fixture", sessionId: "two", phase: "ready"}]
    waitForRendering(view)
    const first = child("agentRow-one")
    const second = child("agentRow-two")
    mouseMove(first, 20, 20); wait(20)
    const originalY = second.y
    snapshots = [live("working"), {provider: "fixture", sessionId: "two", phase: "waiting"}]
    wait(0)
    compare(second.modelData.phase, "waiting"); compare(second.y, originalY)
    mouseMove(test, test.width - 1, test.height - 1)
    tryCompare(second, "y", 0)
  }
  // Render a populated waiting-agent detail scene to ensure clean visual layout without runtime warnings.
  function test_render_fixture() {
    snapshots = [live("waiting", {name: "Synthetic agent", action: "Approval needed in the agent app", model: "Reported model", project: "Demonstration project", tool: "test runner", limits: [
      {window: "5h", source: "Synthetic provider fixture", usedPercent: 31, remainingPercent: 69, resetAt: "2026-11-09T20:00:00Z"},
      {window: "weekly", source: "Synthetic provider fixture", usedPercent: 12}
    ]})]
    hub.selectAgent("fixture", "one")
    waitForRendering(scene)

  }

  // Verify followSession button shows inline confirmation on activation and resets when auto-follow resumes.
  function test_followSessionInlineConfirmation() {
    snapshots = [live("working"), {provider: "other", sessionId: "two", phase: "ready"}]
    view.inspect(hub.agentCluster.agents[1], false)
    const follow = child("followSession")
    const successMark = findChild(follow, "followSession.successMark")
    compare(follow.submitState, "idle")
    follow.forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(follow.submitState, "success")
    compare(follow.opacity, 1)
    compare(successMark.opacity, 1)
    hub.followAutomatically()
    compare(follow.submitState, "idle")
  }
}
