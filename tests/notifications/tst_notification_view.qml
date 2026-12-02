// Qt Quick test suite for NotificationView filtering, app group disclosure, keyboard navigation, and inline feedback.
import QtQuick
import QtTest
import "../.." as Island

TestCase {
  id: test
  name: "NotificationView"
  width: 500; height: 1000; visible: true; when: windowShown

  property var daemonRows: []
  property bool daemonQuiet: false
  property var notifications: null
  property var view: null
  property double baseTs: 0

  // Hub stub and component factories for isolated NotificationState and NotificationView testing.
  QtObject {
    id: testHub
    property var notificationState: test.notifications
    property color ink: "white"
    property color mutedInk: "gray"
    property color accent: "white"
    property color warning: "orange"
    property bool motionEnabled: false
    property bool instantPanelChange: false
    property string opened: ""
    function tr(key) {
      const formats = {
        noticeUnreadWithCount: "Unread %1", noticeUnreadFrom: "Unread from %1",
        noticeSourceTotal: "%1 total", noticeSourceUnread: "%1 unread",
        noticeAttentionWithCount: "Attention %1"
      }
      return formats[key] || key
    }
    function notificationColor(priority) { return accent }
    function withoutPanelMotion(change) { change() }
  }

  Component {
    id: stateComponent
    Island.NotificationState {
      enabled: true
      historyEnabled: false
      transientBlocked: true
      ipc: ({
        islandHistory: function() {
          return { ran: true, output: JSON.stringify({ quiet: test.daemonQuiet, rows: test.daemonRows }) }
        },
        openFromIsland: function(key) { testHub.opened = key }
      })
    }
  }

  Component {
    id: viewComponent
    Island.NotificationView {
      hub: testHub
      width: 420
    }
  }

  // Helpers for seeding daemon history, locating buttons/targets, and toggling app groups via keyboard.
  function seedHistory(rows, quiet) {
    notifications.queue = []
    test.daemonRows = rows
    test.daemonQuiet = !!quiet
    notifications.historyEnabled = true
    notifications.syncHistory()
    notifications.historyEnabled = false
  }

  function controls(item, name) {
    let result = []
    if (item.text === name && item.Accessible.role === Accessible.Button) result.push(item)
    for (let child of item.children || []) result = result.concat(controls(child, name))
    return result
  }
  function target(name) { return findChild(view, "notice." + name) }
  function toggleSource(source) {
    target("source." + source).forceActiveFocus()
    keyClick(Qt.Key_Return)
  }

  // Instantiate NotificationState and NotificationView with a two-row default history fixture.
  function init() {
    baseTs = Date.now() / 1000
    testHub.opened = ""
    daemonRows = []
    daemonQuiet = false
    notifications = stateComponent.createObject(test)
    verify(notifications !== null)
    tryVerify(function() { return notifications.readStateReady }, 3000)
    view = viewComponent.createObject(test)
    verify(view !== null)
    seedHistory([
      {key: "normal", app: "Example", summary: "<b>literal</b>", detail: "Details", priority: "informational", read: false, acknowledged: false, ts: baseTs},
      {key: "urgent", app: "Example", summary: "Needs attention", priority: "critical", read: false, acknowledged: false, ts: baseTs - 1}
    ])
    wait(50)
  }

  // Tear down view before state to avoid dangling bindings.
  function cleanup() {
    if (view) { view.destroy(); view = null; wait(0) }
    if (notifications) { notifications.destroy(); notifications = null }
  }

  // Verify urgent/unread filter counts, mark-all-read action, and focus fallback when unread becomes empty.
  function test_filters_and_mark_all() {
    compare(view.rows.length, 2)
    mouseClick(target("filter.urgent")); compare(view.rows.length, 1)
    compare(target("filter.urgent").text, "Attention 1")
    compare(view.rows[0].key, "urgent")
    mouseClick(target("filter.unread")); compare(view.rows.length, 2)
    compare(target("filter.unread").text, "Unread 2")
    const markAll = controls(view, "markAllRead")[0]
    markAll.forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(view.rows.length, 0)
    compare(notifications.unreadCount, 0)
    verify(!markAll.visible)
    verify(target("filter.unread").activeFocus)
    mouseClick(target("filter.urgent")); compare(view.rows.length, 1)
  }

  // Verify app source groups start collapsed with accurate summary badges and toggle independently.
  function test_app_groups_start_collapsed_and_open_independently() {
    seedHistory([
      {key: "normal", app: "Example", summary: "First", read: false, ts: baseTs + 3},
      {key: "urgent", app: "Example", summary: "Second", read: true, priority: "critical", ts: baseTs + 2},
      {key: "other", app: "Another", summary: "Third", read: false, ts: baseTs + 1}
    ])
    wait(50)
    compare(target("source.Another").Accessible.description, "1 total, 1 unread")
    compare(target("source.Example").Accessible.description, "2 total, 1 unread, Attention 1")
    verify(target("sourceUnread.Example").visible)
    verify(target("sourceAttention.Example").visible)
    verify(!target("row.normal")); verify(!target("row.urgent")); verify(!target("row.other"))
    verify(!target("source.Example").Accessible.checked)

    mouseClick(target("source.Example"))
    verify(target("row.normal")); verify(target("row.urgent")); verify(!target("row.other"))
    verify(target("source.Example").Accessible.checked)
    verify(target("source.Example").activeFocus)
    keyClick(Qt.Key_Return)
    verify(!target("row.normal")); verify(!target("row.urgent"))
  }

  // Verify manually expanded source groups stay open across filter changes and history toggles.
  function test_manual_open_survives_filter_and_history_changes() {
    toggleSource("Example")
    mouseClick(target("filter.urgent"))
    verify(target("row.urgent"))
    verify(!target("row.normal"))
    view.historyOpen = true
    view.historyOpen = false
    mouseClick(target("filter.all"))
    view.historyOpen = true
    verify(target("row.normal"))
    verify(target("source.Example").Accessible.checked)
  }

  // Verify source grouping keys use raw app names safely, including empty strings and "__proto__".
  function test_source_identity_uses_the_raw_app() {
    // An app named like the fallback still needs its own group. Object keys are valid app labels.
    seedHistory([
      {key: "fallback", app: "", summary: "No source", ts: baseTs + 3},
      {key: "named", app: "notification", summary: "Real app", ts: baseTs + 2},
      {key: "prototype", app: "__proto__", summary: "Unusual app name", ts: baseTs + 1}
    ])
    compare(view.sourceGroups.length, 3)
    verify(!target("row.prototype"))
    toggleSource("__proto__")
    verify(target("row.prototype"))
    verify(!target("row.fallback"))
    verify(!target("row.named"))
  }

  // Verify focus falls back to the unread filter button if the focused source group disappears.
  function test_source_disappears_while_focused() {
    mouseClick(target("filter.unread"))
    target("source.Example").forceActiveFocus()
    notifications.markAllRead()
    verify(!target("source.Example"))
    verify(target("filter.unread").activeFocus)
  }

  // Verify opening a notice delegates to IPC and acknowledging a critical notice clears transient state.
  function test_acknowledge_and_open() {
    toggleSource("Example")
    waitForRendering(target("row.normal"))
    verify(!target("open.normal").visible)
    mouseClick(target("row.normal"))
    tryCompare(target("open.normal"), "visible", true)
    waitForRendering(target("open.normal"))
    mouseClick(target("open.normal"))
    compare(testHub.opened, "normal")
    verify(notifications.queue.find(n => n.key === "normal").read)

    verify(notifications.ingest({key: "urgent", app: "Example", summary: "Needs attention", priority: "critical", ts: baseTs - 1}))
    compare(notifications.transientKey, "urgent")
    mouseClick(target("row.urgent"))
    tryCompare(target("mark.urgent"), "visible", true)
    verify(!target("open.normal").visible)
    waitForRendering(target("mark.urgent"))
    mouseClick(target("mark.urgent"))
    const urgent = notifications.queue.find(n => n.key === "urgent")
    verify(urgent.read); verify(urgent.acknowledged)
    verify(!notifications.transientActive)
    compare(notifications.transientKey, "")
    mouseClick(target("filter.urgent")); compare(view.rows.length, 0)
  }

  // Verify incoming rows keep an expanded disclosure row, its controls, and active focus intact.
  function test_keyboard_disclosure_survives_incoming_rows() {
    toggleSource("Example")
    const row = target("row.normal")
    verify(!target("body.normal").visible)
    compare(target("title.normal").textFormat, Text.PlainText)
    row.forceActiveFocus()
    keyClick(Qt.Key_Return)
    verify(target("body.normal").visible)
    keyClick(Qt.Key_Tab)
    verify(target("open.normal").activeFocus)

    // A new arrival inserts ahead of the open row without rebuilding its controls.
    verify(notifications.ingest({key: "other", app: "Another", summary: "New app", ts: baseTs + 1}))
    verify(notifications.ingest({key: "new", app: "Example", summary: "New arrival", priority: "informational", ts: baseTs + 2}))
    verify(target("source.Another"))
    verify(!target("row.other"))
    compare(target("row.normal"), row)
    verify(target("open.normal").activeFocus)
    verify(target("body.normal").visible)
    keyClick(Qt.Key_Escape)
    verify(row.activeFocus)
    verify(!target("body.normal").visible)
    verify(!notifications.queue.find(n => n.key === "normal").read)
  }

  // Verify marking the last unread item read under the unread filter returns focus to the filter tab.
  function test_mark_read_from_unread_returns_focus_to_filter() {
    mouseClick(target("filter.unread"))
    toggleSource("Example")
    const row = target("row.normal")
    row.forceActiveFocus()
    keyClick(Qt.Key_Return)
    target("mark.normal").forceActiveFocus()
    keyClick(Qt.Key_Space)
    verify(notifications.queue.find(n => n.key === "normal").read)
    verify(!target("row.normal"))
    verify(target("filter.unread").activeFocus)
  }

  // Verify critical alerts respect collapsed groups and avoid hijacking expanded row disclosures.
  function test_urgent_alert_respects_manual_group_disclosure() {
    // Urgent arrivals show on the header until the user opens its group.
    verify(notifications.ingest({key: "urgent", app: "Example", summary: "Needs attention", priority: "critical", ts: baseTs - 1}))
    view.historyOpen = true
    verify(!target("row.urgent"))
    verify(target("sourceAttention.Example").visible)
    toggleSource("Example")
    verify(target("row.urgent"))
    verify(!target("mark.urgent").visible)
    view.historyOpen = false
    view.historyOpen = true
    verify(target("mark.urgent").visible)
    verify(!target("open.normal").visible)

    toggleSource("Example")
    verify(!target("row.urgent"))
    compare(view.expandedKey, "")
    verify(notifications.dismissActive(false))
    verify(notifications.ingest({key: "urgent", app: "Example", summary: "Needs attention 2", priority: "critical", ts: baseTs}))
    verify(!target("row.urgent"))

    toggleSource("Example")
    view.historyOpen = false
    verify(notifications.dismissActive(false))
    view.historyOpen = true
    verify(!target("mark.urgent").visible)

    target("row.normal").forceActiveFocus()
    keyClick(Qt.Key_Return)
    verify(target("body.normal").visible)
    verify(notifications.ingest({key: "urgent", app: "Example", summary: "Needs attention 3", priority: "critical", ts: baseTs + 1}))
    verify(!target("mark.urgent").visible)
    verify(target("body.normal").visible)
  }

  // Verify compact mode renders only the active notice acknowledge action without history controls.
  function test_compact_notice() {
    verify(notifications.ingest({key: "urgent", app: "Example", summary: "Needs attention", priority: "critical", ts: baseTs - 1}))
    view.compact = true
    compare(controls(view, "markAllRead").filter(c => c.visible).length, 0)
    compare(controls(view, "noticeAcknowledge").length, 1)
    const acknowledge = target("mark.urgent")
    waitForRendering(acknowledge)
    mouseClick(acknowledge)
    verify(!notifications.transientActive)
    verify(notifications.queue.find(n => n.key === "urgent").acknowledged)
  }

  // Verify inline checkmark receipts for single-row read and markAllRead reset when new unread mail arrives.
  function test_inlineStatusFeedbackForReadAndMarkAll() {
    toggleSource("Example")
    waitForRendering(target("row.normal"))
    const dot = target("unreadDot.normal")
    const confirmedNormal = target("confirmed.normal")
    verify(dot.visible)
    compare(dot.opacity, 1)
    compare(confirmedNormal.opacity, 0)

    mouseClick(target("row.normal"))
    tryCompare(target("mark.normal"), "visible", true)
    waitForRendering(target("mark.normal"))
    mouseClick(target("mark.normal"))
    verify(notifications.queue.find(n => n.key === "normal").read)
    compare(dot.opacity, 0)
    compare(confirmedNormal.opacity, 1)

    // Urgent is still unread, so Mark all read is visible and clickable.
    const markAll = controls(view, "markAllRead")[0]
    const markAllDone = target("markAllDone")
    verify(markAll.visible)
    compare(markAllDone.opacity, 0)
    mouseClick(markAll)
    compare(notifications.unreadCount, 0)
    verify(!markAll.visible)
    verify(markAllDone.visible)
    compare(markAllDone.opacity, 1)

    mouseClick(target("row.urgent"))
    tryCompare(target("mark.urgent"), "visible", true)
    waitForRendering(target("mark.urgent"))
    mouseClick(target("mark.urgent"))
    compare(target("confirmed.urgent").opacity, 1)

    // A newly arriving unread notification restores Mark all read and clears the done receipt.
    verify(notifications.ingest({key: "fresh", app: "Example", summary: "Fresh", priority: "informational", ts: baseTs + 5}))
    verify(!markAllDone.visible)
    compare(markAllDone.opacity, 0)
  }
}
