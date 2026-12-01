import QtQuick
import QtTest
import "../.." as Island

TestCase {
  id: test
  name: "NotificationView"
  width: 500; height: 1000; visible: true; when: windowShown

  QtObject {
    id: hub
    property var notificationQueue: []
    property string notificationFilter: "all"
    property bool notificationQuiet: false
    property string transientNotificationKey: ""
    property var activeNotice: notificationQueue.find(n => n.key === transientNotificationKey) || ({})
    property int unreadCount: notificationQueue.filter(n => !n.read).length
    property color ink: "white"
    property color mutedInk: "gray"
    property color accent: "white"
    property color warning: "orange"
    property bool motionEnabled: false
    property string opened: ""
    property int finishes: 0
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
    function markAllNotificationsRead() { notificationQueue = notificationQueue.map(n => Object.assign({}, n, {read: true})) }
    function openNotificationFromHistory(key) { opened = key }
    function updateNotice(key, read, acknowledged) {
      notificationQueue = notificationQueue.map(n => n.key === key ? Object.assign({}, n, {read: read, acknowledged: acknowledged}) : n)
    }
    function finishNotice(acknowledge) { finishes++ }
  }
  Island.NotificationView { id: view; hub: hub; width: 420 }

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
  function init() {
    hub.notificationFilter = "all"; hub.notificationQuiet = false; hub.opened = ""; hub.finishes = 0
    hub.transientNotificationKey = ""
    view.historyOpen = false
    view.expandedKey = ""
    view.expandedSources = ({})
    hub.notificationQueue = [
      {key: "normal", app: "Example", summary: "<b>literal</b>", detail: "Details", priority: "informational", read: false, acknowledged: false, persistent: false},
      {key: "urgent", app: "Example", summary: "Needs attention", priority: "critical", read: false, acknowledged: false, persistent: true}
    ]
    view.compact = false; wait(50)
  }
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
    compare(hub.unreadCount, 0)
    verify(!markAll.visible)
    verify(target("filter.unread").activeFocus)
    mouseClick(target("filter.urgent")); compare(view.rows.length, 1)
  }
  function test_app_groups_start_collapsed_and_open_independently() {
    hub.notificationQueue = [
      {key: "normal", app: "Example", summary: "First", read: false},
      {key: "urgent", app: "Example", summary: "Second", read: true, persistent: true},
      {key: "other", app: "Another", summary: "Third", read: false}
    ]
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
  function test_source_identity_uses_the_raw_app() {
    // An app named like the fallback still needs its own group. Object keys are valid app labels.
    hub.notificationQueue = [
      {key: "fallback", app: "", summary: "No source"},
      {key: "named", app: "notification", summary: "Real app"},
      {key: "prototype", app: "__proto__", summary: "Unusual app name"}
    ]
    compare(view.sourceGroups.length, 3)
    verify(!target("row.prototype"))
    toggleSource("__proto__")
    verify(target("row.prototype"))
    verify(!target("row.fallback"))
    verify(!target("row.named"))
  }
  function test_source_disappears_while_focused() {
    mouseClick(target("filter.unread"))
    target("source.Example").forceActiveFocus()
    hub.markAllNotificationsRead()
    verify(!target("source.Example"))
    verify(target("filter.unread").activeFocus)
  }
  function test_acknowledge_and_open() {
    toggleSource("Example")
    waitForRendering(target("row.normal"))
    verify(!target("open.normal").visible)
    mouseClick(target("row.normal"))
    tryCompare(target("open.normal"), "visible", true)
    waitForRendering(target("open.normal"))
    mouseClick(target("open.normal")); compare(hub.opened, "normal")

    hub.transientNotificationKey = "urgent"
    mouseClick(target("row.urgent"))
    tryCompare(target("mark.urgent"), "visible", true)
    verify(!target("open.normal").visible)
    waitForRendering(target("mark.urgent"))
    mouseClick(target("mark.urgent"))
    verify(hub.notificationQueue[1].read); verify(hub.notificationQueue[1].acknowledged)
    compare(hub.finishes, 1)
    mouseClick(target("filter.urgent")); compare(view.rows.length, 0)
  }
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
    hub.notificationQueue = [
      {key: "other", app: "Another", summary: "New app"},
      {key: "new", app: "Example", summary: "New arrival", priority: "informational"},
      ...hub.notificationQueue
    ]
    verify(target("source.Another"))
    verify(!target("row.other"))
    compare(target("row.normal"), row)
    verify(target("open.normal").activeFocus)
    verify(target("body.normal").visible)
    keyClick(Qt.Key_Escape)
    verify(row.activeFocus)
    verify(!target("body.normal").visible)
    verify(!hub.notificationQueue.find(n => n.key === "normal").read)
  }
  function test_mark_read_from_unread_returns_focus_to_filter() {
    mouseClick(target("filter.unread"))
    toggleSource("Example")
    const row = target("row.normal")
    row.forceActiveFocus()
    keyClick(Qt.Key_Return)
    target("mark.normal").forceActiveFocus()
    keyClick(Qt.Key_Space)
    verify(hub.notificationQueue[0].read)
    verify(!target("row.normal"))
    verify(target("filter.unread").activeFocus)
  }
  function test_urgent_alert_respects_manual_group_disclosure() {
    // Urgent arrivals show on the header until the user opens its group.
    hub.transientNotificationKey = "urgent"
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
    hub.transientNotificationKey = ""
    hub.transientNotificationKey = "urgent"
    verify(!target("row.urgent"))

    toggleSource("Example")
    view.historyOpen = false
    hub.transientNotificationKey = ""
    view.historyOpen = true
    verify(!target("mark.urgent").visible)

    target("row.normal").forceActiveFocus()
    keyClick(Qt.Key_Return)
    verify(target("body.normal").visible)
    hub.transientNotificationKey = "urgent"
    verify(!target("mark.urgent").visible)
    verify(target("body.normal").visible)
  }
  function test_compact_notice() {
    hub.transientNotificationKey = "urgent"
    view.compact = true
    compare(controls(view, "markAllRead").filter(c => c.visible).length, 0)
    compare(controls(view, "noticeAcknowledge").length, 1)
    const acknowledge = target("mark.urgent")
    waitForRendering(acknowledge)
    mouseClick(acknowledge); compare(hub.finishes, 1)
  }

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
    verify(hub.notificationQueue[0].read)
    compare(dot.opacity, 0)
    compare(confirmedNormal.opacity, 1)

    // Urgent is still unread, so Mark all read is visible and clickable.
    const markAll = controls(view, "markAllRead")[0]
    const markAllDone = target("markAllDone")
    verify(markAll.visible)
    compare(markAllDone.opacity, 0)
    mouseClick(markAll)
    compare(hub.unreadCount, 0)
    verify(!markAll.visible)
    verify(markAllDone.visible)
    compare(markAllDone.opacity, 1)

    mouseClick(target("row.urgent"))
    tryCompare(target("mark.urgent"), "visible", true)
    waitForRendering(target("mark.urgent"))
    mouseClick(target("mark.urgent"))
    compare(target("confirmed.urgent").opacity, 1)

    // A newly arriving unread notification restores Mark all read and clears the done receipt.
    hub.notificationQueue = [
      {key: "fresh", app: "Example", summary: "Fresh", read: false, acknowledged: false, persistent: false},
      ...hub.notificationQueue
    ]
    verify(!markAllDone.visible)
    compare(markAllDone.opacity, 0)
  }
}
