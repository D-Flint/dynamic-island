import QtQuick
import qs.Commons
import qs.Commons as Commons

Column {
  id: view
  required property var hub
  property bool compact: false
  spacing: 16
  readonly property var rows: hub.notificationQueue.filter(function(n) {
    return hub.notificationFilter === "unread" ? !n.read : hub.notificationFilter === "urgent" ? n.persistent && !n.acknowledged : true
  })
  component Caption: Text {
    textFormat: Text.PlainText
    font.family: Style.font.family
    font.pixelSize: 12
    color: view.hub.ink
    wrapMode: Text.Wrap
  }
  component Button: IslandButton { hub: view.hub }

  Row {
    visible: !view.compact
    width: parent.width; spacing: 8
    Column {
      width: parent.width - 104; spacing: 4
      Caption { text: view.hub.tr("notificationsBell"); font.pixelSize: 22; font.bold: true }
      Caption { text: view.hub.tr("unreadCount").arg(view.hub.unreadCount); color: view.hub.mutedInk }
    }
    Button {
      width: 96; height: 32
      text: view.hub.tr("markAllRead")
      enabled: view.hub.unreadCount > 0
      onClicked: view.hub.markAllNotificationsRead()
    }
  }
  Row {
    visible: !view.compact
    width: parent.width; spacing: 6
    Repeater {
      model: ["all", "unread", "urgent"]
      delegate: Button {
        required property string modelData
        width: (view.width - 12) / 3; height: 32
        text: view.hub.tr(modelData === "all" ? "noticeAll" : modelData === "unread" ? "noticeUnread" : "noticeUrgent")
        checkable: true; selected: view.hub.notificationFilter === modelData
        onClicked: view.hub.notificationFilter = modelData
      }
    }
  }
  Column {
    visible: !view.compact && view.hub.notificationQuiet
    width: parent.width; spacing: 4
    Caption { width: parent.width; text: view.hub.tr("noticeQuiet"); color: view.hub.warning; font.bold: true }
    Caption { width: parent.width; text: view.hub.tr("noticeQuietDetail"); color: view.hub.mutedInk }
  }
  Column {
    width: parent.width; spacing: 18
    visible: !view.compact && view.rows.length === 0
    Item { width: 1; height: 14 }
    Caption { anchors.horizontalCenter: parent.horizontalCenter; text: "󰂚"; font.pixelSize: 30; color: view.hub.mutedInk }
    Caption { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: view.hub.tr(view.hub.notificationQueue.length ? "noticeNoMatch" : "noticeEmpty"); font.pixelSize: 16; font.bold: true }
    Caption { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: view.hub.tr("noticeEmptyDetail"); color: view.hub.mutedInk }
    Item { width: 1; height: 14 }
  }
  Repeater {
    model: view.compact ? [view.hub.activeNotice] : view.rows
    delegate: Column {
      id: entry
      required property var modelData
      width: view.width; spacing: 9
      readonly property color noticeAccent: view.hub.notificationColor(modelData.priority)
      Row {
        width: parent.width; spacing: 8
        Rectangle { width: 6; height: 6; radius: 3; color: entry.noticeAccent; anchors.verticalCenter: parent.verticalCenter; opacity: entry.modelData.read ? 0 : 1 }
        Caption {
          width: parent.width - 68
          text: entry.modelData.app || view.hub.tr("notification")
          font.bold: true; font.pixelSize: 11
          wrapMode: Text.NoWrap; elide: Text.ElideRight; color: view.hub.mutedInk
        }
        Caption {
          width: 46; horizontalAlignment: Text.AlignRight
          text: entry.modelData.ts ? new Date(entry.modelData.ts * 1000).toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), "HH:mm") : ""
          font.pixelSize: 10; color: view.hub.mutedInk
        }
      }
      Caption {
        visible: entry.modelData.persistent || entry.modelData.priority === "important"
        text: view.hub.tr("noticePriority." + entry.modelData.priority)
        color: entry.noticeAccent; font.pixelSize: 11; font.bold: true
      }
      Caption {
        width: parent.width
        text: entry.modelData.summary || ""
        font.pixelSize: view.compact ? 14 : 15; font.bold: true
        maximumLineCount: 3; elide: Text.ElideRight
      }
      Caption {
        width: parent.width; visible: !!entry.modelData.detail
        text: entry.modelData.detail || ""
        color: view.hub.mutedInk; maximumLineCount: 6; elide: Text.ElideRight
      }
      Row {
        width: parent.width; spacing: 6
        Button {
          width: (parent.width - 6) / 2; height: 32
          text: view.hub.tr("openNotification")
          onClicked: view.hub.openNotificationFromHistory(entry.modelData.key)
        }
        Button {
          width: (parent.width - 6) / 2; height: 32
          text: view.hub.tr(entry.modelData.persistent && !entry.modelData.acknowledged ? "noticeAcknowledge" : "noticeRead")
          enabled: !entry.modelData.read || (entry.modelData.persistent && !entry.modelData.acknowledged)
          accent: entry.noticeAccent
          selected: entry.modelData.persistent && !entry.modelData.acknowledged
          onClicked: {
            // Updating the model can destroy this delegate synchronously.
            var target = view.hub
            var key = entry.modelData.key
            var persistent = entry.modelData.persistent
            var active = key === target.transientNotificationKey
            target.updateNotice(key, true, persistent)
            if (active) target.finishNotice(false)
          }
        }
      }
      Rectangle { width: parent.width; height: 1; color: "#20ffffff" }
    }
  }
  Caption {
    visible: !view.compact
    width: parent.width; text: view.hub.tr("noticeRetention")
    font.pixelSize: 10; color: view.hub.mutedInk
  }
}
