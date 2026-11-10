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
  QtObject {
    id: hub
    property var agentCluster: Model.consolidateAgents(test.snapshots, selectedAgentKey)
    property string selectedAgentKey: ""
    property string effectiveAgentKey: selectedAgentKey
    property string agentsView: "list"
    property bool motionEnabled: false
    property color accent: "#6EE7B7"
    property color ink: "#FFFFFF"
    property color mutedInk: "#A1A1AA"
    function tr(key) { return key }
    function revealFocus(item) {}
    function selectAgent(provider, session) { selectedAgentKey = provider + "\0" + session; agentsView = "detail"; view.focusDetail() }
  }
  Rectangle {
    id: scene
    width: 500; height: view.implicitHeight + 32; color: "#08090B"
    Island.AgentView { id: view; hub: hub; x: 16; y: 16; width: parent.width - 32 }
  }
  function child(name) { return findChild(view, name) }
  function live(phase, metadata) { return {provider: "fixture", providerLabel: "Fixture", sessionId: "one", phase: phase, metadata: metadata || {}, source: "Synthetic fixture", timeline: [{phase: phase, at: 1794227400}]} }
  function init() {
    hub.selectedAgentKey = ""; hub.agentsView = "list"; hub.motionEnabled = false
    snapshots = [live("working", {action: "Running tests", activity: "executing"})]
    wait(0)
  }
  function test_keyboard_selection_and_stability() {
    const row = child("agentRow-one")
    row.forceActiveFocus(); keyClick(Qt.Key_Return)
    compare(hub.agentsView, "detail"); compare(view.detail.sessionId, "one")
    snapshots = [live("ready"), {provider: "other", sessionId: "two", phase: "waiting"}]
    compare(view.detail.sessionId, "one"); compare(view.detail.phase, "ready")
    child("agentsBack").forceActiveFocus(); keyClick(Qt.Key_Space)
    compare(hub.agentsView, "list"); compare(hub.selectedAgentKey, "fixture\0one")
  }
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
  function test_plain_text_and_window_separation() {
    snapshots = [live("waiting", {action: "<img src='https://invalid'>", model: "Reported model", project: "Fixture", tool: "tests", limits: [
      {window: "weekly", source: "Provider weekly", usedPercent: 72},
      {source: "Unknown window", remainingPercent: 22}
    ]})]
    hub.selectAgent("fixture", "one")
    compare(child("agentAction").textFormat, Text.PlainText)
    compare(child("agentAction").text, "<img src='https://invalid'>")
    compare(child("fiveHourUnavailable").visible, true)
    compare(view.limitTitle(view.detail.limits[0]), "quotaWeekly")
    compare(view.limitTitle(view.detail.limits[1]), "quotaUnspecified")
    verify(!findChild(view, "approve")); verify(!findChild(view, "cancel"))
  }
  Island.AgentIcon { id: icon; phase: "working"; activity: "executing"; motion: true }
  function test_state_motion_and_reduced_motion() {
    icon.phase = "working"; icon.activity = "executing"; icon.motion = true
    compare(icon.rotating, true)
    icon.motion = false; compare(icon.rotating, false); compare(icon.breathing, false)
    icon.motion = true; icon.activity = "thinking"; compare(icon.breathing, true)
    icon.activity = ""; compare(icon.breathing, true); compare(icon.rotating, false)
    icon.phase = "waiting"; compare(icon.rotating, false); compare(icon.breathing, true)
    icon.phase = "error"; compare(icon.breathing, false)
    icon.phase = "ready"; wait(250); compare(icon.breathing, false)
    icon.visible = false; icon.phase = "waiting"; compare(icon.breathing, false)
    icon.visible = true
  }
  function test_long_metadata_and_narrow_layout() {
    snapshots = [live("working", {action: "Long action ".repeat(40), project: "<b>".repeat(100), model: "M".repeat(300), tool: "tool ".repeat(40)})]
    hub.selectAgent("fixture", "one")
    view.width = 285; wait(0)
    verify(child("agentAction").width <= view.width)
    verify(child("agentAction").lineCount <= 3)
    verify(child("agentsBack").x + child("agentsBack").width <= view.width)
    view.width = 468
  }
  function test_render_fixture() {
    snapshots = [live("waiting", {name: "Synthetic agent", action: "Approval needed in the agent app", model: "Reported model", project: "Demonstration project", tool: "test runner", limits: [
      {window: "5h", source: "Synthetic provider fixture", usedPercent: 31, remainingPercent: 69, resetAt: "2026-11-09T20:00:00Z"},
      {window: "weekly", source: "Synthetic provider fixture", usedPercent: 12}
    ]})]
    hub.selectAgent("fixture", "one")
    waitForRendering(scene)
    grabImage(scene).save(Qt.resolvedUrl("../../review-assets/agents-session-fixture.png").toString().replace(/^file:\/\//, ""))
  }
}
