// Agents panel view displaying provider capacity summaries, live agent sessions, and a per-session detail inspector.
import QtQuick
import qs.Commons
import qs.Commons as Commons
import "IslandModel.js" as Island

Column {
  id: view
  // Layout height budgets, active detail/capacity lookups, list restoration state, and follow-confirmation timer.
  required property var hub
  property real availableHeight: 360
  readonly property real listBudget: Math.max(164, availableHeight - 90)
  readonly property real sessionBudget: Math.min(rowsContent.height, Math.max(64, listBudget * 0.45))
  property bool pinnedPanel: false
  spacing: 12
  readonly property var detail: Island.agentDetail(hub.agentCluster, hub.effectiveAgentKey.split("\0")[0] || "", hub.effectiveAgentKey.split("\0")[1] || "")
  readonly property bool detailing: hub.agentsView === "detail" && !!detail
  readonly property var capacity: detail ? hub.agentCluster.capacities.find(function(p) { return p.provider === view.detail.provider }) : null
  property string originKey: ""
  property real originScroll: 0
  property bool restoringList: false
  property string focusedRowKey: ""
  property bool historyOpen: false
  property string followedConfirmKey: ""
  readonly property bool interacting: listHover.hovered || !!focusedRowKey || detailing || sessions.moving || restoringList
  Timer { id: followConfirmTimer; interval: 1400; onTriggered: view.followedConfirmKey = "" }

  // Identity-only ListModel keeps delegates, focus and scroll alive on telemetry.
  ListModel { id: identities }
  ListModel { id: providerIdentities }
  // Reconcile provider and session identity lists in place without reordering rows while the user interacts.
  function key(row) { return row.provider + "\0" + row.sessionId }
  function syncRows() {
    var providers = hub.agentCluster.capacities.map(function(p) { return p.provider })
    for (var p = providerIdentities.count - 1; p >= 0; p--)
      if (providers.indexOf(providerIdentities.get(p).providerId) < 0) providerIdentities.remove(p)
    for (var q = 0; q < providers.length; q++)
      if (q >= providerIdentities.count || providerIdentities.get(q).providerId !== providers[q]) providerIdentities.insert(q, {providerId: providers[q]})
    var target = hub.agentCluster.agents.map(key)
    if (interacting) {
      var old = []
      for (var j = 0; j < identities.count; j++) old.push(identities.get(j).identity)
      target = old.concat(target.filter(function(k) { return old.indexOf(k) < 0 }))
    }
    for (var i = identities.count - 1; i >= 0; i--)
      if (target.indexOf(identities.get(i).identity) < 0) identities.remove(i)
    for (var n = 0; n < target.length; n++) {
      var found = -1
      for (var k = n; k < identities.count; k++) if (identities.get(k).identity === target[n]) { found = k; break }
      if (found < 0) identities.insert(n, {identity: target[n]})
      else if (found !== n) identities.move(found, n, 1)
    }
  }
  // Keep identity models synced with hub updates and clear stale follow-confirmation badges.
  Connections {
    target: view.hub
    function onAgentClusterChanged() { view.syncRows() }
    function onEffectiveFollowedAgentKeyChanged() {
      if (view.hub.effectiveFollowedAgentKey !== view.followedConfirmKey) {
        followConfirmTimer.stop()
        view.followedConfirmKey = ""
      }
    }
  }
  Component.onCompleted: syncRows()
  onInteractingChanged: if (!interacting) syncRows()
  // Pointer-driven opacity reveal animation and visibility/motion cleanup guards.
  function reveal(pointer) {
    var running = entrance.running
    entrance.stop()
    if (!pointer || !hub.motionEnabled || !visible) { opacity = 1; return }
    if (!running) opacity = 0.72
    entrance.restart()
  }
  NumberAnimation { id: entrance; target: view; property: "opacity"; to: 1; duration: Style.duration(160); easing.type: Easing.OutCubic }
  onVisibleChanged: if (!visible) { entrance.stop(); opacity = 1; followConfirmTimer.stop(); followedConfirmKey = "" }
  Connections { target: view.hub; function onMotionEnabledChanged() { if (!view.hub.motionEnabled) { entrance.stop(); view.opacity = 1 } } }
  // Navigate into a session's detail inspector while recording list origin for back restoration.
  function inspect(row, pointer) {
    originKey = key(row); originScroll = sessions.contentY; historyOpen = false
    hub.selectAgent(row.provider, row.sessionId)
    reveal(pointer)
  }
  // Expose clickable/keyboard navigation targets and restore list focus/scroll when leaving detail view.
  function navigationTargets() {
    var targets = []
    if (detailing) {
      var back = backButton.mapToItem(view, 0, 0)
      targets.push({kind: "back", x: back.x, y: back.y, width: backButton.width, height: backButton.height})
    } else {
      for (var i = 0; i < agentRows.count; i++) {
        var row = agentRows.itemAt(i)
        if (row.y < sessions.contentY || row.y + row.height > sessions.contentY + sessions.height) continue
        var position = row.mapToItem(view, 0, 0)
        targets.push({kind: "session", provider: row.modelData.provider, sessionId: row.modelData.sessionId, x: position.x, y: position.y, width: row.width, height: row.height})
      }
    }
    return targets
  }
  function focusDetail() { if (visible && detailing) backButton.forceActiveFocus() }
  function returnToList(pointer, provider) {
    restoringList = true
    hub.agentsView = "list"
    reveal(pointer)
    Qt.callLater(function() {
      if (provider) {
        for (var c = 0; c < capacityRows.count; c++) {
          var section = capacityRows.itemAt(c)
          if (section.modelData.provider === provider) {
            capacities.contentY = Math.min(section.y, Math.max(0, capacities.contentHeight - capacities.height))
            section.forceActiveFocus(); hub.revealFocus(capacities); view.restoringList = false; return
          }
        }
      }
      for (var i = 0; i < agentRows.count; i++) {
        var row = agentRows.itemAt(i)
        if (row.identity === originKey) {
          sessions.contentY = Math.max(0, Math.min(view.originScroll, sessions.contentHeight - sessions.height))
          row.forceActiveFocus(); view.restoringList = false; return
        }
      }
      overviewTitle.forceActiveFocus(); view.restoringList = false
    })
  }
  // Keyboard back-navigation shortcuts (Escape, Back, Backspace) while in detail mode.
  Keys.onEscapePressed: function(event) { if (detailing) returnToList(false, ""); else event.accepted = false }
  Keys.onBackPressed: if (detailing) returnToList(false, "")
  Keys.onPressed: function(event) { if (event.key === Qt.Key_Backspace && detailing) { returnToList(false, ""); event.accepted = true } }
  // Display formatting helpers for agent phases, session labels, quota windows, and relative reset times.
  function phaseText(row) { return hub.tr("agent." + (row ? row.phase : "offline")) }
  function label(row) { return Island.sessionLabel(row, hub.agentCluster.agents) }
  function limitTitle(row) { return row.window === "5h" ? hub.tr("quotaWindow5h") : row.window === "weekly" ? hub.tr("quotaWeekly") : row.window === "unknown" ? hub.tr("quotaUnspecified") : row.window }
  function limitValues(row) {
    if (row.status === "awaiting") return hub.tr("quotaAwaiting")
    var parts = []
    var remaining = Island.remainingQuotaPercent(row)
    if (remaining !== null) parts.push(hub.tr("quotaRemaining").arg(Commons.I18n.formatNumber(remaining)))
    if (row.remainingAllowance) parts.push(hub.tr("quotaAllowance").arg(row.remainingAllowance))
    return parts.join(" · ") || hub.tr("quotaValueUnavailable")
  }
  function overviewValue(row) {
    if (row.status === "awaiting") return hub.tr("quotaAwaiting")
    var remaining = Island.remainingQuotaPercent(row)
    if (remaining !== null) return hub.tr("quotaRemaining").arg(Commons.I18n.formatNumber(remaining))
    return hub.tr("quotaValueUnavailable")
  }
  function localTime(at) { return new Date(at).toLocaleString(Qt.locale(Commons.I18n.formatLocale), "yyyy-MM-dd HH:mm:ss t") }
  function resetText(row) {
    if (!row.resetAt) return hub.tr("quotaResetUnknown")
    var now = hub.capacityNow || Date.now()
    var minutes = Math.max(0, Math.ceil((Date.parse(row.resetAt) - now) / 60000))
    return row.status === "awaiting" ? hub.tr("quotaResetPassed") : minutes < 60 ? hub.tr("quotaResetMinutes").arg(minutes) : minutes < 1440 ? hub.tr("quotaResetHours").arg(Math.ceil(minutes / 60)) : hub.tr("quotaResetDays").arg(Math.ceil(minutes / 1440))
  }
  // Local reusable text, hairline divider, and pointer/keyboard-aware action button components.
  component Caption: Text {
    textFormat: Text.PlainText; font.family: Style.font.family
    font.pixelSize: 12; color: view.hub.ink
    wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
    Accessible.name: text
  }
  component Divider: Rectangle { width: view.width; height: 1; color: "#22dfdfdf" }
  component NavButton: IslandButton {
    id: nav
    hub: view.hub
    property bool pointerActivation: false
    PointHandler { acceptedButtons: Qt.LeftButton; onActiveChanged: if (active) nav.pointerActivation = true }
    Keys.onReturnPressed: { pointerActivation = false; if (enabled) clicked() }
    Keys.onSpacePressed: { pointerActivation = false; if (enabled) clicked() }
    Accessible.onPressAction: { pointerActivation = false; clicked() }
  }

  // Overview mode: header summary, provider quota meters, live session list, and panel actions.
  Column {
    id: overview
    width: parent.width; spacing: 10; visible: !view.detailing
    // Overview header showing title and live/attention session counts.
    Row {
      width: parent.width; spacing: 8
      Caption { id: overviewTitle; width: parent.width * 0.3; text: view.hub.tr("agents"); font.pixelSize: 17; font.bold: true }
      Caption { width: parent.width * 0.7 - 8; anchors.verticalCenter: parent.verticalCenter; horizontalAlignment: Text.AlignRight
        text: view.hub.tr("agentsLive").arg(view.hub.agentCluster.total) + (view.hub.agentCluster.attentionCount ? " · " + view.hub.tr("agentAttention").arg(view.hub.agentCluster.attentionCount) : ""); color: view.hub.mutedInk }
    }
    // Scrollable provider capacity section with keyboard scrolling and per-window remaining meters.
    Flickable {
      id: capacities; objectName: "providerCapacity"
      width: parent.width; height: Math.min(capacityContent.implicitHeight, Math.max(100, view.listBudget - view.sessionBudget))
      contentHeight: capacityContent.implicitHeight; contentWidth: width; clip: true; boundsBehavior: Flickable.StopAtBounds
      Column {
        id: capacityContent; width: parent.width; spacing: 14
        Repeater {
          id: capacityRows; model: providerIdentities
          delegate: Column {
            id: providerSection
            required property string providerId
            readonly property var modelData: view.hub.agentCluster.capacities.find(function(p) { return p.provider === providerSection.providerId }) || {provider: providerId, providerLabel: providerId, sessionCount: 0, windows: []}
            objectName: "capacity-" + modelData.provider
            width: capacityContent.width; spacing: 6
            activeFocusOnTab: true
            Accessible.role: Accessible.Grouping
            Accessible.name: modelData.providerLabel + "; " + view.hub.tr("providerSessions").arg(modelData.sessionCount)
            onActiveFocusChanged: if (activeFocus) { capacities.contentY = Math.min(y, Math.max(0, capacities.contentHeight - capacities.height)); view.hub.revealFocus(capacities) }
            Keys.onDownPressed: capacities.contentY = Math.min(capacities.contentY + 24, Math.max(0, capacities.contentHeight - capacities.height))
            Keys.onUpPressed: capacities.contentY = Math.max(0, capacities.contentY - 24)
            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_PageDown) capacities.contentY = Math.min(capacities.contentY + capacities.height, Math.max(0, capacities.contentHeight - capacities.height))
              else if (event.key === Qt.Key_PageUp) capacities.contentY = Math.max(0, capacities.contentY - capacities.height)
              else if (event.key === Qt.Key_Home) capacities.contentY = 0
              else if (event.key === Qt.Key_End) capacities.contentY = Math.max(0, capacities.contentHeight - capacities.height)
              else { event.accepted = false; return }
              event.accepted = true
            }
            Rectangle { x: 0; y: 0; width: parent.width; height: 1; color: providerSection.activeFocus ? view.hub.ink : "transparent" }
            Caption { width: parent.width; text: providerSection.modelData.providerLabel; font.bold: true }
            Caption { width: parent.width; visible: !Island.overviewWindows(providerSection.modelData.windows).length; text: view.hub.tr("quotaUnavailable"); color: view.hub.mutedInk }
            Repeater {
              model: Island.overviewWindows(providerSection.modelData.windows)
              delegate: Column {
                id: windowRow
                required property var modelData
                width: providerSection.width; spacing: 3
                Caption { width: parent.width; text: (windowRow.modelData.window === "5h" || windowRow.modelData.window.endsWith("-5h") ? view.hub.tr("quotaWindow5h") : view.hub.tr("quotaWeekly")) + " · " + view.overviewValue(windowRow.modelData) + " · " + view.resetText(windowRow.modelData); font.features: { "tnum": 1 }; font.pixelSize: 11; maximumLineCount: 2 }
                Rectangle {
                  width: parent.width; height: 3; radius: 1; color: "#333333"
                  visible: windowRow.modelData.status === "available" && Island.remainingQuotaPercent(windowRow.modelData) !== null
                  Rectangle { objectName: "remainingQuotaMeter"; height: 3; radius: 1; color: "#cccccc"; width: parent.width * (Island.remainingQuotaPercent(windowRow.modelData) || 0) / 100 }
                }
              }
            }
          }
        }
      }
    }
    // Compact scrollbar indicator for provider capacities.
    Rectangle {
      width: parent.width; height: 2; visible: capacities.contentHeight > capacities.height; color: "#333333"
      Rectangle { x: (parent.width - width) * capacities.contentY / Math.max(1, capacities.contentHeight - capacities.height); width: parent.width * capacities.height / Math.max(1, capacities.contentHeight); height: 2; color: "#999999" }
    }
    Divider { visible: view.hub.agentCluster.total > 0 }
    // Live agent sessions list with identity-stable delegates and empty-state prompt.
    Caption { width: parent.width; text: view.hub.tr("agentSessions"); font.bold: true }
    Caption { width: parent.width; visible: view.hub.agentCluster.total === 0; text: view.hub.tr("noLiveAgents"); color: view.hub.mutedInk }
    Flickable {
      id: sessions; objectName: "agentSessions"
      width: parent.width; height: Math.min(rowsContent.height, Math.max(view.sessionBudget, view.listBudget - capacities.height))
      contentHeight: rowsContent.height; contentWidth: width; clip: true; boundsBehavior: Flickable.StopAtBounds
      HoverHandler { id: listHover }
      Column {
        id: rowsContent; width: parent.width
        Repeater {
          id: agentRows; model: identities
          delegate: Rectangle {
            id: agentRow
            required property string identity
            readonly property var modelData: Island.agentDetail(view.hub.agentCluster, identity.split("\0")[0], identity.split("\0")[1])
            objectName: "agentRow-" + modelData.sessionId
            width: rowsContent.width; height: modelData.action ? 58 : 44; radius: 6
            // Draw an outline only around the row receiving pointer or keyboard input.
            color: "transparent"
            border.width: activeFocus || pointer.containsMouse ? 1 : 0
            border.color: activeFocus ? view.hub.ink : "#8a8a8a"
            // Match IslandButton's subtle pointer-only press scale while keeping keyboard immediate.
            scale: pointer.pressed && view.hub.motionEnabled ? 0.985 : 1
            Behavior on scale { enabled: view.hub.motionEnabled; NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
            Behavior on border.color { enabled: view.hub.motionEnabled; ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: modelData.providerLabel + "; " + view.label(modelData) + "; " + modelData.sessionId + "; " + view.phaseText(modelData) + (modelData.action ? "; " + modelData.action : "")
            Accessible.onPressAction: view.inspect(modelData, false)
            Keys.onReturnPressed: view.inspect(modelData, false)
            Keys.onSpacePressed: view.inspect(modelData, false)
            onActiveFocusChanged: {
              if (activeFocus) {
                view.focusedRowKey = identity
                if (!view.restoringList && y < sessions.contentY) sessions.contentY = y
                else if (!view.restoringList && y + height > sessions.contentY + sessions.height) sessions.contentY = y + height - sessions.height
                view.hub.revealFocus(sessions)
              } else if (view.focusedRowKey === identity) view.focusedRowKey = ""
            }
            AgentProviderIcon { x: 4; width: 18; anchors.verticalCenter: parent.verticalCenter; provider: agentRow.modelData.provider; motion: false }
            Column {
              x: 32; width: parent.width - 40; anchors.verticalCenter: parent.verticalCenter; spacing: 3
              Row {
                width: parent.width; spacing: 8
                Caption { width: Math.max(0, parent.width - rowPhase.implicitWidth - rowStatus.width - 16); maximumLineCount: 1; text: (agentRow.modelData.name ? agentRow.modelData.providerLabel + " / " : "") + view.label(agentRow.modelData); font.bold: true }
                AgentIcon { id: rowStatus; objectName: "agentStatus-" + agentRow.modelData.sessionId; width: 18; height: 18; anchors.verticalCenter: parent.verticalCenter; phase: agentRow.modelData.phase; activity: agentRow.modelData.activity; motion: view.hub.motionEnabled }
                Caption { id: rowPhase; text: view.phaseText(agentRow.modelData); color: view.hub.mutedInk }
              }
              Caption { width: parent.width; visible: !!agentRow.modelData.action; maximumLineCount: 1; text: agentRow.modelData.action; color: view.hub.mutedInk; font.pixelSize: 11 }
            }
            MouseArea { id: pointer; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: view.inspect(agentRow.modelData, true) }
          }
        }
      }
    }
    // Overview footer actions: inspect disconnected follow target, pin panel, or return to auto-follow.
    NavButton { objectName: "selectedDisconnected"; width: parent.width; visible: !!view.detail && view.detail.phase === "offline"; text: hub.tr("inspectDisconnected"); onClicked: { hub.agentsView = "detail"; view.focusDetail(); view.reveal(pointerActivation); pointerActivation = false } }
    NavButton { objectName: "pinAgents"; width: parent.width; visible: !view.pinnedPanel && typeof hub.pinCategory === "function"; text: hub.tr("pinPanel"); onClicked: hub.pinCategory("agents") }
    NavButton { objectName: "agentsAutomatic"; width: parent.width; visible: !!hub.effectiveFollowedAgentKey; text: hub.tr("followAutomatically"); onClicked: hub.followAutomatically() }
  }

  // Detail mode: session metadata, follow pinning, shared provider capacity summary, and observed timeline.
  Column {
    id: detailContent
    visible: view.detailing; width: parent.width; spacing: 10
    // Detail navigation bar with back-to-list and optional pin-panel controls.
    Row {
      width: parent.width; spacing: 8
      NavButton { id: backButton; objectName: "agentsBack"; width: Math.min(140, parent.width - 80); text: hub.tr("allAgents"); onClicked: { view.returnToList(pointerActivation, ""); pointerActivation = false } }
      NavButton { width: parent.width - backButton.width - 8; visible: !view.pinnedPanel && typeof hub.pinCategory === "function"; text: hub.tr("pinPanel"); onClicked: hub.pinCategory("agents") }
    }
    // Session title, current phase badge, and opt-in metadata lines (action, project, model, tool, context).
    Caption { width: parent.width; text: view.detail ? (view.detail.name ? view.detail.providerLabel + " / " : "") + view.label(view.detail) : ""; font.pixelSize: 17; font.bold: true }
    Row {
      width: parent.width; spacing: 8
      AgentIcon { width: 24; height: 24; phase: view.detail ? view.detail.phase : "offline"; activity: view.detail ? view.detail.activity : ""; motion: view.hub.motionEnabled }
      Caption { objectName: "agentPhase"; width: parent.width - 32; anchors.verticalCenter: parent.verticalCenter; text: view.phaseText(view.detail) }
    }
    Caption { objectName: "agentDisconnected"; width: parent.width; visible: !!view.detail && view.detail.phase === "offline"; text: view.hub.tr(view.detail && view.detail.missing ? "agentMissing" : "agentDisconnected"); color: view.hub.mutedInk }
    Caption { objectName: "agentAction"; width: parent.width; visible: !!view.detail && view.detail.phase !== "offline"; text: view.detail && view.detail.action ? view.detail.action : view.hub.tr("actionUnreported"); color: view.hub.mutedInk }
    Caption { width: parent.width; visible: !!view.detail && view.detail.phase === "waiting"; text: view.hub.tr("respondInProvider").arg(view.detail ? view.detail.providerLabel : "") }
    Caption { width: parent.width; visible: !!view.detail && !!view.detail.project; text: view.hub.tr("agentProject").arg(view.detail ? view.detail.project : "") }
    Caption { width: parent.width; visible: !!view.detail && !!view.detail.model; text: view.hub.tr("agentModel").arg(view.detail ? view.detail.model : "") }
    Caption { width: parent.width; visible: !!view.detail && !!view.detail.tool; text: view.hub.tr("agentTool").arg(view.detail ? view.detail.tool : "") }
    Caption { width: parent.width; visible: !!view.detail && !!view.detail.context; text: view.detail ? view.detail.context : ""; color: view.hub.mutedInk }
    Caption { width: parent.width; visible: !!view.detail && !!view.detail.title; text: view.detail ? view.detail.title : ""; color: view.hub.mutedInk }
    // Follow-pinning actions for locking the Island onto this session or returning to automatic selection.
    NavButton {
      objectName: "followSession"
      width: parent.width
      submitState: !!view.detail && view.followedConfirmKey === view.key(view.detail) && hub.effectiveFollowedAgentKey === view.followedConfirmKey ? "success" : "idle"
      text: hub.tr(view.detail && hub.effectiveFollowedAgentKey === view.key(view.detail) ? "followingSession" : "followThisSession")
      enabled: !!view.detail && hub.effectiveFollowedAgentKey !== view.key(view.detail)
      onClicked: {
        const targetKey = view.key(view.detail)
        hub.followAgent(view.detail.provider, view.detail.sessionId)
        view.followedConfirmKey = targetKey
        followConfirmTimer.restart()
        pointerActivation = false
      }
    }
    NavButton { width: parent.width; visible: !!hub.effectiveFollowedAgentKey; text: hub.tr("followAutomatically"); onClicked: hub.followAutomatically() }
    Divider {}
    // Shared provider capacity summary and deep-link back to the provider's capacity section.
    Caption { width: parent.width; text: view.hub.tr("capacityShared").arg(view.detail ? view.detail.providerLabel : ""); font.bold: true }
    Caption { objectName: "sharedCapacitySummary"; width: parent.width; color: view.hub.mutedInk; text: view.capacity && Island.overviewWindows(view.capacity.windows).length ? Island.overviewWindows(view.capacity.windows).map(function(q) { return (q.window === "5h" || q.window.endsWith("-5h") ? view.hub.tr("quotaWindow5h") : view.hub.tr("quotaWeekly")) + " · " + view.overviewValue(q) + " · " + view.resetText(q) }).join("; ") : view.hub.tr("quotaUnavailable") }
    NavButton { objectName: "showProviderCapacity"; width: parent.width; enabled: !!view.capacity; text: hub.tr("showProviderCapacity"); onClicked: { view.returnToList(pointerActivation, view.detail.provider); pointerActivation = false } }
    Divider {}
    // Collapsible observed timeline of recent phase/action transitions and telemetry source footer.
    NavButton { objectName: "historyToggle"; width: parent.width; checkable: true; selected: view.historyOpen; text: hub.tr("observedTimeline") + (view.historyOpen ? " −" : " +"); onClicked: view.historyOpen = !view.historyOpen }
    Column {
      visible: view.historyOpen; width: parent.width; spacing: 6
      Caption { width: parent.width; visible: !view.detail || !view.detail.timeline.length; text: view.hub.tr("timelineUnavailable"); color: view.hub.mutedInk }
      Repeater {
        model: view.detail ? view.detail.timeline.slice().reverse() : []
        delegate: Caption {
          required property var modelData
          width: detailContent.width; font.pixelSize: 11; color: view.hub.mutedInk
          text: view.localTime(modelData.at * 1000) + " · " + view.phaseText(modelData) + (modelData.action ? " · " + modelData.action : "") + (modelData.tool ? " · " + modelData.tool : "")
        }
      }
      Caption { width: parent.width; text: view.hub.tr("telemetrySource").arg(view.detail && view.detail.source ? view.detail.source : view.hub.tr("quotaUnknown")); color: view.hub.mutedInk; font.pixelSize: 10 }
    }
  }
}
