import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons

// Dynamic Island notification presentation view: renders either a single active
// preview card in compact pill mode or the source-grouped, filterable 24-hour
// history list inside the expanded hub.
Column {
  id: view
  required property var hub
  readonly property var notifications: hub.notificationState
  // Compact mode renders only the active transient preview; hub mode shows full history.
  property bool compact: false
  property bool historyOpen: false
  property string expandedKey: ""
  // Transient inline confirmation state for "Mark all read" and per-notice actions.
  property bool allReadConfirmed: false
  property bool instantFeedback: false
  property string confirmedNoticeKey: ""
  property string confirmedNoticeLabel: ""
  readonly property bool feedbackMotion: view.hub.motionEnabled && !view.instantFeedback
  spacing: compact ? 16 : 8

  // Clear inline read/acknowledge confirmations without locking repeat actions.
  Timer { id: allReadConfirmTimer; interval: 1400; onTriggered: { view.allReadConfirmed = false; view.instantFeedback = false } }
  Timer { id: noticeConfirmTimer; interval: 1400; onTriggered: { view.confirmedNoticeKey = ""; view.confirmedNoticeLabel = ""; view.instantFeedback = false } }
  function confirmNotice(key, label, instant) {
    instantFeedback = instant
    confirmedNoticeKey = key
    confirmedNoticeLabel = label
    noticeConfirmTimer.restart()
  }

  // Filter the 24-hour queue by the active tab and group visible rows by source app.
  readonly property var rows: notifications.queue.filter(function(n) {
    return notifications.filter === "unread" ? !n.read : notifications.filter === "urgent" ? n.persistent && !n.acknowledged : true
  })
  readonly property var displayed: compact ? (notifications.activeNotice.key ? [notifications.activeNotice] : []) : rows
  readonly property var noticesByKey: {
    const notices = Object.create(null)
    for (const row of displayed) notices[row.key] = row
    return notices
  }
  readonly property var sourceGroups: {
    const groups = Object.create(null)
    const ordered = []
    for (const row of displayed) {
      const sourceKey = sourceIdentity(row)
      if (!groups[sourceKey]) {
        groups[sourceKey] = {key: sourceKey, label: row.app || hub.tr("notification"), rows: [], unread: 0, attention: 0}
        ordered.push(groups[sourceKey])
      }
      const group = groups[sourceKey]
      group.rows.push(row)
      if (!row.read) group.unread++
      if (needsAttention(row)) group.attention++
    }
    return ordered
  }
  readonly property int attentionCount: notifications.urgentCount
  // Store only sources explicitly opened by the user, so new sources start collapsed.
  property var expandedSources: ({})
  function needsAttention(notice) { return !!notice.persistent && !notice.acknowledged }

  // Use the raw source for identity so translated fallback labels cannot merge with app names.
  function sourceIdentity(notice) { return "source:" + (notice.app || "") }
  function toggleSource(sourceKey) {
    const next = Object.assign({}, expandedSources)
    if (next[sourceKey]) {
      if (expandedKey && noticesByKey[expandedKey] && sourceIdentity(noticesByKey[expandedKey]) === sourceKey)
        expandedKey = ""
      delete next[sourceKey]
    } else {
      next[sourceKey] = true
    }
    expandedSources = next
  }

  // Keep source headers and notification rows keyed so new arrivals preserve open rows and focus.
  ListModel { id: identities }
  // Build the flat ordered list of visible source headers and expanded group rows.
  function desiredIdentities() {
    const result = []
    for (const group of sourceGroups) {
      if (!compact) result.push({identity: group.key, rowType: "source", source: group.label,
        noticeKey: "", count: group.rows.length, unread: group.unread, attention: group.attention})
      if (compact || expandedSources[group.key]) {
        for (const row of group.rows) result.push({identity: "notice:" + row.key,
          rowType: "notice", noticeKey: row.key, source: group.label, count: 0, unread: 0, attention: 0})
      }
    }
    return result
  }
  // Return keyboard focus to the active filter button when a focused row leaves.
  function focusFilter() {
    const index = ["all", "unread", "urgent"].indexOf(notifications.filter)
    const button = filters.itemAt(Math.max(0, index))
    if (button) button.forceActiveFocus()
  }
  // Diff identities in place with remove/move/insert/set so surviving delegates
  // retain focus and animations across queue updates.
  function syncRows() {
    if (expandedKey && !noticesByKey[expandedKey]) expandedKey = ""
    const desired = desiredIdentities()
    const wanted = Object.create(null)
    for (const item of desired) wanted[item.identity] = true
    for (let i = identities.count - 1; i >= 0; i--) {
      const item = identities.get(i)
      if (!wanted[item.identity]) {
        if (!compact && entries.itemAt(i)?.activeFocus) focusFilter()
        identities.remove(i)
      }
    }
    for (let i = 0; i < desired.length; i++) {
      const identity = desired[i].identity
      let index = i
      while (index < identities.count && identities.get(index).identity !== identity) index++
      if (index === identities.count) {
        identities.insert(i, desired[i])
      } else {
        if (index !== i) identities.move(index, i, 1)
        identities.set(i, desired[i])
      }
    }
  }
  // Synchronize row model, auto-expand critical notices in open groups, and reset
  // transient confirmation badges whenever the history drawer hides or closes.
  Connections {
    target: view
    function onDisplayedChanged() { view.syncRows() }
  }
  Connections {
    target: view.notifications
    function onFilterChanged() { view.expandedKey = "" }
    function onTransientKeyChanged() {
      if (view.historyOpen && !view.expandedKey) view.expandActiveNotice()
    }
    function onUnreadCountChanged() {
      if (view.notifications.unreadCount > 0) {
        allReadConfirmTimer.stop()
        view.allReadConfirmed = false
      }
    }
  }
  Connections {
    target: view
    function onExpandedSourcesChanged() { view.syncRows() }
  }
  Component.onCompleted: syncRows()
  onVisibleChanged: if (!visible) {
    allReadConfirmTimer.stop()
    noticeConfirmTimer.stop()
    allReadConfirmed = false
    confirmedNoticeKey = ""
    confirmedNoticeLabel = ""
    instantFeedback = false
  }
  onHistoryOpenChanged: {
    if (historyOpen) {
      expandedKey = ""
      expandActiveNotice()
    } else {
      allReadConfirmTimer.stop()
      noticeConfirmTimer.stop()
      allReadConfirmed = false
      confirmedNoticeKey = ""
      confirmedNoticeLabel = ""
      instantFeedback = false
    }
  }
  function expandActiveNotice() {
    // Surface critical actions only inside groups the user has opened.
    const active = notifications.activeNotice
    if (needsAttention(active) && noticesByKey[active.key] && expandedSources[sourceIdentity(active)])
      expandedKey = active.key
  }

  // Shared view-scoped typography, button wrapper, and disclosure chevron.
  component Caption: Text {
    textFormat: Text.PlainText
    font.family: Style.font.family
    font.pixelSize: 12
    color: view.hub.ink
    wrapMode: Text.Wrap
  }
  component Button: IslandButton { hub: view.hub }
  component Chevron: Row {
    width: 9; height: 2; spacing: -1
    Accessible.ignored: true
    Behavior on rotation { enabled: view.hub.motionEnabled && !view.hub.instantPanelChange; NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
    Rectangle { width: 5; height: 1.5; rotation: 45; color: view.hub.mutedInk }
    Rectangle { width: 5; height: 1.5; rotation: -45; color: view.hub.mutedInk }
  }

  // Hub header with title, "Mark all read" action, and its in-place completion badge.
  RowLayout {
    visible: !view.compact
    width: parent.width; height: 34; spacing: 8
    Caption {
      Layout.fillWidth: true
      text: view.hub.tr("notificationsBell")
      font.pixelSize: 18; font.bold: true
    }
    Button {
      text: view.hub.tr("markAllRead")
      visible: view.notifications.unreadCount > 0
      instantActivation: true
      onClicked: {
        const instant = !!view.hub.instantPanelChange
        if (activeFocus) view.focusFilter()
        view.notifications.markAllRead()
        if (view.notifications.unreadCount === 0) {
          view.instantFeedback = instant
          view.allReadConfirmed = true
          allReadConfirmTimer.restart()
        }
      }
    }
    // Confirm Mark all read in place once the action button leaves.
    Item {
      id: markAllDone
      objectName: "notice.markAllDone"
      Layout.alignment: Qt.AlignVCenter
      implicitWidth: markAllDoneRow.implicitWidth
      implicitHeight: markAllDoneRow.implicitHeight
      visible: view.notifications.unreadCount === 0 && opacity > 0
      opacity: view.allReadConfirmed ? 1 : 0
      scale: view.allReadConfirmed || !view.feedbackMotion ? 1 : 0.95
      Behavior on opacity { enabled: view.feedbackMotion; NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
      Behavior on scale { enabled: view.feedbackMotion; NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
      Accessible.role: Accessible.StaticText
      Accessible.name: view.allReadConfirmed ? view.hub.tr("noticeAllMarkedRead") : ""
      Row {
        id: markAllDoneRow
        spacing: 4
        Caption { text: "✓"; font.pixelSize: 11; font.bold: true; color: view.hub.ink }
        Caption { text: view.hub.tr("noticeAllMarkedRead"); font.pixelSize: 11; color: view.hub.mutedInk }
      }
    }
  }
  // Filter tabs ("all", "unread", "urgent") showing live badge counts when non-zero.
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
        text: {
          if (modelData === "all") return view.hub.tr("noticeAll")
          const unreadFilter = modelData === "unread"
          const count = unreadFilter ? view.notifications.unreadCount : view.attentionCount
          if (count > 0) return view.hub.tr(unreadFilter ? "noticeUnreadWithCount" : "noticeAttentionWithCount")
            .arg(Commons.I18n.formatNumber(count))
          return view.hub.tr(unreadFilter ? "noticeUnread" : "noticeUrgent")
        }
        checkable: true; selected: view.notifications.filter === modelData
        instantActivation: true
        onClicked: view.notifications.filter = modelData
      }
    }
  }
  // Quiet-mode notice and empty-state copy tailored to the active filter tab.
  Caption {
    visible: !view.compact && view.notifications.quiet
    width: parent.width
    text: view.hub.tr("noticeQuiet")
    color: view.hub.mutedInk
  }
  Caption {
    visible: !view.compact && view.rows.length === 0
    width: parent.width; topPadding: 16; bottomPadding: 16
    horizontalAlignment: Text.AlignHCenter
    text: view.hub.tr(view.notifications.filter === "unread" ? "noticeNoUnread"
      : view.notifications.filter === "urgent" ? "noticeNoAttention" : "noticeEmpty")
    color: view.hub.mutedInk
  }
  // Unified repeater rendering both collapsible source-group headers and individual
  // notification disclosure rows while keeping Escape/focus navigation intact.
  Column {
    width: parent.width
    Repeater {
      id: entries
      model: identities
      delegate: FocusScope {
        id: entry
        required property string identity
        required property string rowType
        required property string source
        required property string noticeKey
        required property int count
        required property int unread
        required property int attention
        readonly property bool sourceHeader: rowType === "source"
        readonly property var notice: view.noticesByKey[noticeKey] || ({})
        readonly property bool expanded: !sourceHeader && (view.compact || view.expandedKey === noticeKey)
        readonly property bool needsAttention: view.needsAttention(notice)
        readonly property color noticeAccent: view.hub.notificationColor(notice.priority)
        readonly property string appName: notice.app || view.hub.tr("notification")
        readonly property string clockTime: notice.ts
          ? new Date(notice.ts * 1000).toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), "HH:mm") : ""
        readonly property string priorityLabel: notice.persistent || notice.priority === "important"
          ? view.hub.tr("noticePriority." + notice.priority) : ""
        readonly property string totalLabel: view.hub.tr("noticeSourceTotal").arg(Commons.I18n.formatNumber(count))
        readonly property string unreadLabel: unread > 0
          ? view.hub.tr("noticeSourceUnread").arg(Commons.I18n.formatNumber(unread)) : ""
        readonly property string attentionLabel: attention > 0
          ? view.hub.tr("noticeAttentionWithCount").arg(Commons.I18n.formatNumber(attention)) : ""
        width: view.width
        height: sourceHeader ? sourceHeading.height + 8 : content.implicitHeight

        Keys.onEscapePressed: function(event) {
          if (view.compact || !entry.expanded) { event.accepted = false; return }
          view.hub.withoutPanelMotion(function() {
            disclosure.forceActiveFocus()
            view.expandedKey = ""
          })
        }
        // Collapsible source-group header showing unread, attention, and total counts.
        Button {
          id: sourceHeading
          objectName: "notice.source." + entry.source
          visible: entry.sourceHeader
          y: 8
          width: parent.width
          height: 34
          accessibleName: entry.source
          Accessible.description: [entry.totalLabel, entry.unreadLabel, entry.attentionLabel].filter(Boolean).join(", ")
          checkable: true
          selected: !!view.expandedSources[entry.identity]
          // The arrow shows disclosure state. Keep resting outlines for actual selection.
          border.width: activeFocus || hover.hovered ? 1 : 0
          border.color: activeFocus ? view.hub.ink : "#8a8a8a"
          instantActivation: true
          onClicked: {
            forceActiveFocus()
            view.toggleSource(entry.identity)
          }
          HoverHandler { id: hover }
          RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 8; anchors.rightMargin: 9
            spacing: 8
            Accessible.ignored: true
            Chevron { rotation: sourceHeading.selected ? 0 : -90 }
            Caption {
              Layout.fillWidth: true
              text: entry.source
              font.pixelSize: 13; font.bold: true
              wrapMode: Text.NoWrap; elide: Text.ElideRight
            }
            Caption {
              objectName: "notice.sourceUnread." + entry.source
              visible: !!entry.unreadLabel
              text: entry.unreadLabel
              color: view.hub.mutedInk
            }
            Caption {
              objectName: "notice.sourceAttention." + entry.source
              visible: !!entry.attentionLabel
              text: entry.attentionLabel
              font.bold: true
            }
            Caption {
              text: entry.totalLabel
              color: view.hub.mutedInk
            }
          }
        }
        // Individual notification entry: clickable disclosure header plus expandable
        // detail body and open/acknowledge action row.
        Column {
          id: content
          width: parent.width
          visible: !entry.sourceHeader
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
                entry.priorityLabel, entry.clockTime
              ].filter(Boolean).join(", ")
              // The outline marks an open disclosure while its content stays on the glass.
              checkable: true; selected: entry.expanded
              instantActivation: true
              onClicked: view.expandedKey = entry.expanded ? "" : entry.noticeKey
            }
            // Title, inline confirmation badge, timestamp, priority tag, and compact app metadata.
            Column {
              id: heading
              x: view.compact ? 0 : 27; y: view.compact ? 0 : 8
              width: parent.width - (view.compact ? 0 : 54)
              spacing: 4
              Accessible.ignored: !view.compact
              RowLayout {
                visible: view.compact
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
                  text: entry.clockTime
                  font.pixelSize: 11; color: view.hub.mutedInk
                }
              }
              RowLayout {
                width: parent.width; spacing: 8
                Caption {
                  objectName: "notice.title." + entry.noticeKey
                  Layout.fillWidth: true
                  text: entry.notice.summary || ""
                  font.pixelSize: 14; font.bold: !entry.notice.read || entry.expanded
                  maximumLineCount: entry.expanded ? 3 : 2
                  elide: Text.ElideRight
                }
                Row {
                  id: noticeConfirmBadge
                  objectName: "notice.confirmed." + entry.noticeKey
                  Layout.alignment: Qt.AlignTop
                  readonly property bool active: !view.compact && view.confirmedNoticeKey === entry.noticeKey
                  spacing: 3
                  opacity: active ? 1 : 0
                  scale: active || !view.feedbackMotion ? 1 : 0.95
                  visible: opacity > 0
                  Behavior on opacity { enabled: view.feedbackMotion; NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
                  Behavior on scale { enabled: view.feedbackMotion; NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
                  Caption { text: "✓"; font.pixelSize: 11; font.bold: true; color: view.hub.ink }
                  Caption { text: view.confirmedNoticeLabel; font.pixelSize: 11; color: view.hub.mutedInk }
                }
                Caption {
                  Layout.alignment: Qt.AlignTop
                  visible: !view.compact && !!entry.clockTime
                  text: entry.clockTime
                  font.pixelSize: 11; color: view.hub.mutedInk
                }
              }
              Caption {
                visible: !view.compact && !!entry.priorityLabel
                text: entry.priorityLabel
                font.pixelSize: 11; color: entry.noticeAccent
              }
            }
            // Animated unread status dot and disclosure chevron (hub mode only).
            Rectangle {
              objectName: "notice.unreadDot." + entry.noticeKey
              visible: !view.compact && opacity > 0
              x: 12; y: 14
              width: 6; height: 6; radius: 3
              color: entry.noticeAccent
              opacity: entry.notice.read ? 0 : 1
              scale: entry.notice.read && view.feedbackMotion ? 0.85 : 1
              Behavior on opacity { enabled: view.feedbackMotion; NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
              Behavior on scale { enabled: view.feedbackMotion; NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
            }
            Chevron {
              visible: !view.compact
              anchors.right: parent.right; anchors.rightMargin: 9
              anchors.verticalCenter: parent.verticalCenter
              rotation: entry.expanded ? 0 : -90
            }
          }
          // Expanded detail body and Open / Mark-read-or-Acknowledge action buttons.
          Column {
            visible: entry.expanded
            x: view.compact ? 0 : 27
            width: parent.width - (view.compact ? 0 : 36)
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
                onClicked: view.notifications.open(entry.noticeKey)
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
                  // Capture owner and confirmation state before acknowledging, which can destroy this delegate.
                  const owner = view
                  const target = view.notifications
                  const key = entry.noticeKey
                  const instant = !!view.hub.instantPanelChange
                  const compact = view.compact
                  const label = view.hub.tr(entry.needsAttention ? "noticeAcknowledged" : "noticeMarkedRead")
                  if (!compact && activeFocus) disclosure.forceActiveFocus()
                  target.acknowledgeOrMarkRead(key)
                  if (!compact) owner.confirmNotice(key, label, instant)
                }
              }
            }
          }
          // A quiet divider separates history entries while their disclosures are idle.
          Rectangle {
            x: view.compact ? 0 : 27
            width: parent.width - x
            height: 1; color: "#20ffffff"
          }
        }
      }
    }
  }
}
