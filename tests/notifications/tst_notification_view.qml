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
    property var activeNotice: notificationQueue[1] || ({})
    property string transientNotificationKey: "urgent"
    property int unreadCount: notificationQueue.filter(n => !n.read).length
    property color ink: "white"
    property color mutedInk: "gray"
    property color accent: "white"
    property color warning: "orange"
    property bool motionEnabled: false
    property string opened: ""
    property int finishes: 0
    function tr(key) { return key === "unreadCount" ? "%1 unread" : key }
    function notificationColor(priority) { return accent }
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
  function init() {
    hub.notificationFilter = "all"; hub.notificationQuiet = false; hub.opened = ""; hub.finishes = 0
    hub.notificationQueue = [
      {key: "normal", app: "Example", summary: "<b>literal</b>", detail: "Details", priority: "informational", read: false, acknowledged: false, persistent: false},
      {key: "urgent", app: "Example", summary: "Needs attention", priority: "critical", read: false, acknowledged: false, persistent: true}
    ]
    view.compact = false; wait(50)
  }
  function test_filters_and_mark_all() {
    compare(view.rows.length, 2)
    mouseClick(controls(view, "noticeUrgent")[0]); compare(view.rows.length, 1)
    compare(view.rows[0].key, "urgent")
    mouseClick(controls(view, "noticeUnread")[0]); compare(view.rows.length, 2)
    mouseClick(controls(view, "markAllRead")[0]); compare(view.rows.length, 0)
    compare(hub.unreadCount, 0)
    mouseClick(controls(view, "noticeUrgent")[0]); compare(view.rows.length, 1)
  }
  function test_acknowledge_and_open() {
    let open = controls(view, "openNotification")
    compare(open.length, 2); mouseClick(open[0]); compare(hub.opened, "normal")
    mouseClick(controls(view, "noticeAcknowledge")[0])
    verify(hub.notificationQueue[1].read); verify(hub.notificationQueue[1].acknowledged)
    compare(hub.finishes, 1)
    wait(50)
    mouseClick(controls(view, "noticeUrgent")[0]); compare(view.rows.length, 0)
  }
  function test_compact_notice() {
    view.compact = true; wait(0)
    compare(controls(view, "markAllRead").filter(c => c.visible).length, 0)
    compare(controls(view, "noticeAcknowledge").length, 1)
    mouseClick(controls(view, "noticeAcknowledge")[0]); compare(hub.finishes, 1)
  }
}
