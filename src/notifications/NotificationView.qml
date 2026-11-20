import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons

Column {
  id: view
  required property var hub
  property bool compact: false
  property bool historyOpen: false
  property string expandedKey: ""
  spacing: compact ? 16 : 8

  readonly property var rows: hub.notificationQueue.filter(function(n) {
    return hub.notificationFilter === "unread" ? !n.read : hub.notificationFilter === "urgent" ? n.persistent && !n.acknowledged : true
  })
  readonly property var displayed: compact ? (hub.activeNotice.key ? [hub.activeNotice] : []) : rows
  readonly property var noticesByKey: {
    const notices = Object.create(null)
    for (const row of displayed) notices[row.key] = row
    return notices
  }

  // Incoming events and read-state updates must keep existing rows and keyboard focus alive.
  ListModel { id: identities }
  function focusFilter() {
    const index = ["all", "unread", "urgent"].indexOf(hub.notificationFilter)
    const button = filters.itemAt(Math.max(0, index))
    if (button) button.forceActiveFocus()
  }
  function syncRows() {
    if (expandedKey && !noticesByKey[expandedKey]) expandedKey = ""
    for (let i = identities.count - 1; i >= 0; i--) {
      if (!noticesByKey[identities.get(i).noticeKey]) {
        if (!compact && entries.itemAt(i)?.activeFocus) focusFilter()
        identities.remove(i)
      }
    }
    for (let i = 0; i < displayed.length; i++) {
      const key = displayed[i].key
      let index = i
      while (index < identities.count && identities.get(index).noticeKey !== key) index++
      if (index === identities.count) identities.insert(i, {noticeKey: key})
      else if (index !== i) identities.move(index, i, 1)
    }
  }
  Connections {
    target: view
    function onDisplayedChanged() { view.syncRows() }
  }
  Connections {
    target: view.hub
    function onNotificationFilterChanged() { view.expandedKey = "" }
    function onTransientNotificationKeyChanged() {
      if (view.historyOpen && !view.expandedKey) view.expandActiveNotice()
    }
  }
  Component.onCompleted: syncRows()
  onHistoryOpenChanged: if (historyOpen) {
    expandedKey = ""
    expandActiveNotice()
  }
  function expandActiveNotice() {
    // Surface a critical alert's actions without interrupting a row the user is reading.
    const active = hub.activeNotice
    if (active.persistent && !active.acknowledged && noticesByKey[active.key]) expandedKey = active.key
  }

  component Caption: Text {
    textFormat: Text.PlainText
    font.family: Style.font.family
    font.pixelSize: 12
    color: view.hub.ink
    wrapMode: Text.Wrap
  }
  component Button: IslandButton { hub: view.hub }

  RowLayout {
    visible: !view.compact
    width: parent.width; spacing: 8
    Caption {
      Layout.fillWidth: true
      text: view.hub.tr("notificationsBell")
      font.pixelSize: 18; font.bold: true
    }
    Button {
      text: view.hub.tr("markAllRead")
      visible: view.hub.unreadCount > 0
      instantActivation: true
      onClicked: {
        if (activeFocus) view.focusFilter()
        view.hub.markAllNotificationsRead()
      }
    }
  }
  Row {
    visible: !view.compact
    width: parent.width; spacing: 6
    Repeater {
      id: filters
      model: ["all", "unread", "urgent"]
      delegate: Button {
        required property string modelData
        objectName: "notice.filter." + modelData
        width: (view.width - 12) / 3
        text: modelData === "unread" && view.hub.unreadCount > 0
          ? view.hub.tr("noticeUnreadWithCount").arg(view.hub.unreadCount)
          : view.hub.tr(modelData === "all" ? "noticeAll" : modelData === "unread" ? "noticeUnread" : "noticeUrgent")
        checkable: true; selected: view.hub.notificationFilter === modelData
        instantActivation: true
        onClicked: view.hub.notificationFilter = modelData
      }
    }
  }
  Caption {
    visible: !view.compact && view.hub.notificationQuiet
    width: parent.width
    text: view.hub.tr("noticeQuiet")
    color: view.hub.mutedInk
  }
  Caption {
    visible: !view.compact && view.rows.length === 0
    width: parent.width; topPadding: 16; bottomPadding: 16
    horizontalAlignment: Text.AlignHCenter
    text: view.hub.tr(view.hub.notificationFilter === "unread" ? "noticeNoUnread"
      : view.hub.notificationFilter === "urgent" ? "noticeNoAttention" : "noticeEmpty")
    color: view.hub.mutedInk
  }
  Column {
    width: parent.width
    Repeater {
      id: entries
      model: identities
      delegate: FocusScope {
        id: entry
        required property string noticeKey
        readonly property var notice: view.noticesByKey[noticeKey] || ({})
        readonly property bool expanded: view.compact || view.expandedKey === noticeKey
        readonly property bool needsAttention: !!notice.persistent && !notice.acknowledged
        readonly property color noticeAccent: view.hub.notificationColor(notice.priority)
        readonly property string appName: notice.app || view.hub.tr("notification")
        readonly property string priorityLabel: notice.persistent || notice.priority === "important"
          ? view.hub.tr("noticePriority." + notice.priority) : ""
        width: view.width
        height: content.implicitHeight

        Keys.onEscapePressed: function(event) {
          if (view.compact || !entry.expanded) { event.accepted = false; return }
          view.hub.withoutPanelMotion(function() {
            disclosure.forceActiveFocus()
            view.expandedKey = ""
          })
        }
        Column {
          id: content
          width: parent.width
          Item {
            width: parent.width
            height: heading.implicitHeight + (view.compact ? 0 : 16)

            Button {
              id: disclosure
              objectName: "notice.row." + entry.noticeKey
              anchors.fill: parent
              visible: !view.compact
              accessibleName: entry.notice.summary || entry.appName
              Accessible.description: [
                entry.notice.read ? entry.appName : view.hub.tr("noticeUnreadFrom").arg(entry.appName),
                entry.priorityLabel
              ].filter(Boolean).join(", ")
              // The outline marks an open disclosure while its content stays on the glass.
              checkable: true; selected: entry.expanded
              instantActivation: true
              onClicked: view.expandedKey = entry.expanded ? "" : entry.noticeKey
            }
            Column {
              id: heading
              x: view.compact ? 0 : 8; y: view.compact ? 0 : 8
              width: parent.width - (view.compact ? 0 : 36)
              spacing: 4
              Accessible.ignored: !view.compact
              RowLayout {
                width: parent.width; spacing: 7
                Rectangle {
                  implicitWidth: 6; implicitHeight: 6; radius: 3
                  color: entry.noticeAccent; opacity: entry.notice.read ? 0 : 1
                }
                Caption {
                  Layout.fillWidth: true
                  text: entry.appName
                  font.pixelSize: 11; color: view.hub.mutedInk
                  wrapMode: Text.NoWrap; elide: Text.ElideRight
                }
                Caption {
                  visible: !!entry.priorityLabel
                  text: entry.priorityLabel
                  font.pixelSize: 11; font.bold: true; color: entry.noticeAccent
                }
                Caption {
                  text: entry.notice.ts ? new Date(entry.notice.ts * 1000).toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), "HH:mm") : ""
                  font.pixelSize: 11; color: view.hub.mutedInk
                }
              }
              Caption {
                objectName: "notice.title." + entry.noticeKey
                width: parent.width
                text: entry.notice.summary || ""
                font.pixelSize: 14; font.bold: !entry.notice.read || entry.expanded
                maximumLineCount: entry.expanded ? 3 : 1
                elide: Text.ElideRight
              }
            }
            Row {
              visible: !view.compact
              anchors.right: parent.right; anchors.rightMargin: 9
              anchors.verticalCenter: parent.verticalCenter
              spacing: -1
              rotation: entry.expanded ? 180 : 0
              Rectangle { width: 5; height: 1.5; rotation: 45; color: view.hub.mutedInk }
              Rectangle { width: 5; height: 1.5; rotation: -45; color: view.hub.mutedInk }
            }
          }
          Column {
            visible: entry.expanded
            x: view.compact ? 0 : 8
            width: parent.width - (view.compact ? 0 : 16)
            spacing: 8; bottomPadding: view.compact ? 0 : 8
            Caption {
              objectName: "notice.body." + entry.noticeKey
              width: parent.width; visible: !!entry.notice.detail
              text: entry.notice.detail || ""
              color: view.hub.mutedInk; maximumLineCount: 6; elide: Text.ElideRight
            }
            Row {
              width: parent.width; spacing: 8
              Button {
                objectName: "notice.open." + entry.noticeKey
                width: mark.visible ? (parent.width - 8) / 2 : parent.width
                text: view.hub.tr("openNotification")
                onClicked: view.hub.openNotificationFromHistory(entry.noticeKey)
              }
              Button {
                id: mark
                objectName: "notice.mark." + entry.noticeKey
                width: (parent.width - 8) / 2
                text: view.hub.tr(entry.needsAttention ? "noticeAcknowledge" : "noticeRead")
                visible: view.compact || !entry.notice.read || entry.needsAttention
                enabled: !entry.notice.read || entry.needsAttention
                accent: entry.noticeAccent
                selected: entry.needsAttention
                instantActivation: !view.compact
                onClicked: {
                  // The filtered row can disappear synchronously when its state changes.
                  const target = view.hub
                  const key = entry.noticeKey
                  const persistent = entry.notice.persistent
                  const active = key === target.transientNotificationKey
                  if (!view.compact && activeFocus) disclosure.forceActiveFocus()
                  target.updateNotice(key, true, persistent)
                  if (active) target.finishNotice(false)
                }
              }
            }
          }
          // A quiet divider separates history entries while their disclosures are idle.
          Rectangle { width: parent.width; height: 1; color: "#20ffffff" }
        }
      }
    }
  }
}
