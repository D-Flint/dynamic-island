import QtQuick
import qs.Commons
import qs.Commons as Commons
import "IslandModel.js" as Island

Column {
  id: view
  required property var hub
  spacing: 12
  readonly property var detail: Island.agentDetail(hub.agentCluster, hub.effectiveAgentKey.split("\0")[0] || "", hub.effectiveAgentKey.split("\0")[1] || "")
  readonly property bool detailing: hub.agentsView === "detail" && !!detail
  function focusDetail() { if (visible && detailing) backButton.forceActiveFocus() }
  function phaseText(row) { return hub.tr("agent." + (row ? row.phase : "offline")) }
  function limitTitle(row) { return row.window === "5h" ? hub.tr("quotaWindow5h") : row.window === "weekly" ? hub.tr("quotaWeekly") : row.window === "unknown" ? hub.tr("quotaUnspecified") : row.window }
  function limitValues(row) {
    var parts = []
    if (row.usedPercent !== null) parts.push(hub.tr("quotaUsed").arg(Commons.I18n.formatNumber(row.usedPercent)))
    if (row.remainingPercent !== null) parts.push(hub.tr("quotaRemaining").arg(Commons.I18n.formatNumber(row.remainingPercent)))
    if (row.remainingAllowance) parts.push(hub.tr("quotaAllowance").arg(row.remainingAllowance))
    return parts.join(" · ") || hub.tr("quotaValueUnavailable")
  }
  function timeText(at) { return new Date(at * 1000).toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), "HH:mm:ss") }
  component Caption: Text {
    textFormat: Text.PlainText; font.family: Style.font.family
    font.pixelSize: 12; color: view.hub.ink
    wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
  }
  Row {
    width: parent.width; spacing: 8
    Caption { width: parent.width - (view.detailing ? 100 : 0); anchors.verticalCenter: parent.verticalCenter
      text: view.detailing ? view.hub.tr("agentDetail") : view.hub.tr("agentsLive").arg(Commons.I18n.formatNumber(view.hub.agentCluster.total))
      font.pixelSize: 17; font.bold: true }
    IslandButton { id: backButton; objectName: "agentsBack"; hub: view.hub; visible: view.detailing; width: 92; text: hub.tr("allAgents"); onClicked: { hub.agentsView = "list"; Qt.callLater(function() { var row = agentRows.itemAt(0); if (row) row.forceActiveFocus() }) } }
  }

  Column {
    visible: !view.detailing; width: parent.width; spacing: 8
    Caption { width: parent.width; visible: view.hub.agentCluster.total === 0; text: view.hub.tr("noLiveAgents"); color: view.hub.mutedInk }
    Repeater {
      id: agentRows
      model: view.hub.agentCluster.agents
      delegate: Rectangle {
        id: agentRow
        required property var modelData
        objectName: "agentRow-" + modelData.sessionId
        width: view.width; height: 62; radius: 10
        color: pointer.containsMouse ? "#1c1c1c" : "transparent"
        border.width: activeFocus ? 1 : 0; border.color: view.hub.ink
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: (modelData.name || modelData.providerLabel) + ": " + view.phaseText(modelData) + (modelData.action ? "; " + modelData.action : "")
        function choose() { view.hub.selectAgent(modelData.provider, modelData.sessionId) }
        Accessible.onPressAction: choose()
        Keys.onReturnPressed: choose()
        Keys.onSpacePressed: choose()
        onActiveFocusChanged: if (activeFocus) view.hub.revealFocus(this)
        AgentIcon { x: 4; anchors.verticalCenter: parent.verticalCenter; phase: agentRow.modelData.phase; activity: agentRow.modelData.activity; motion: view.hub.motionEnabled }
        Column {
          x: 42; width: parent.width - 50; anchors.verticalCenter: parent.verticalCenter; spacing: 3
          Caption { width: parent.width; maximumLineCount: 1; text: (agentRow.modelData.name || agentRow.modelData.providerLabel) + " · " + view.phaseText(agentRow.modelData); font.bold: true }
          Caption { width: parent.width; maximumLineCount: 1; text: agentRow.modelData.action || agentRow.modelData.title || view.hub.tr("contextUnreported"); color: view.hub.mutedInk; font.pixelSize: 11 }
        }
        MouseArea { id: pointer; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: agentRow.choose() }
      }
    }
    Caption { width: parent.width; visible: view.hub.agentCluster.disconnectedCount > 0; text: view.hub.tr("agentsDisconnected").arg(Commons.I18n.formatNumber(view.hub.agentCluster.disconnectedCount)); color: view.hub.mutedInk; font.pixelSize: 11 }
    IslandButton { objectName: "selectedDisconnected"; hub: view.hub; width: parent.width
      visible: !!view.detail && view.detail.phase === "offline"
      text: hub.tr("inspectDisconnected"); onClicked: hub.agentsView = "detail" }
    IslandButton { objectName: "agentsAutomatic"; hub: view.hub; width: parent.width; visible: !!hub.selectedAgentKey
      text: hub.tr("followPrimary"); onClicked: hub.selectedAgentKey = "" }
  }

  Column {
    visible: view.detailing; width: parent.width; spacing: 12
    Row {
      width: parent.width; spacing: 12
      AgentIcon { width: 34; height: 34; phase: view.detail ? view.detail.phase : "offline"; activity: view.detail ? view.detail.activity : ""; motion: view.hub.motionEnabled }
      Column { width: parent.width - 46; spacing: 3
        Caption { width: parent.width; text: view.detail ? (view.detail.name || view.detail.providerLabel) : ""; font.pixelSize: 19; font.bold: true }
        Caption { objectName: "agentPhase"; width: parent.width; text: view.phaseText(view.detail); color: view.detail && view.detail.attention ? "#c1c1c1" : view.hub.mutedInk }
      }
    }
    Caption { objectName: "agentDisconnected"; width: parent.width; visible: !!view.detail && view.detail.phase === "offline"; text: view.hub.tr(view.detail && view.detail.missing ? "agentMissing" : "agentDisconnected"); color: "#c1c1c1" }
    Caption { width: parent.width; visible: !!view.detail && !!view.detail.title; text: view.detail ? view.detail.title : ""; color: view.hub.mutedInk }
    Caption { width: parent.width; visible: !!view.detail && !!view.detail.model; text: view.hub.tr("agentModel").arg(view.detail ? view.detail.model : "") }
    Caption { width: parent.width; visible: !!view.detail && !!view.detail.project; text: view.hub.tr("agentProject").arg(view.detail ? view.detail.project : "") }
    Column { width: parent.width; spacing: 4; visible: !!view.detail && view.detail.phase !== "offline"
      Caption { width: parent.width; text: view.hub.tr("currentStep"); font.bold: true }
      Caption { objectName: "agentAction"; width: parent.width; text: view.detail && view.detail.action ? view.detail.action : view.hub.tr("actionUnreported"); color: view.hub.mutedInk }
      Caption { width: parent.width; visible: !!view.detail && !!view.detail.tool; text: view.hub.tr("agentTool").arg(view.detail ? view.detail.tool : ""); color: view.hub.mutedInk }
      Caption { width: parent.width; visible: !!view.detail && !!view.detail.context; text: view.detail ? view.detail.context : ""; color: view.hub.mutedInk }
      Caption { width: parent.width; visible: !!view.detail && view.detail.phase === "waiting"; text: view.hub.tr("respondInAgent"); color: "#c1c1c1" }
    }
    Rectangle { width: parent.width; height: 1; color: "#22dfdfdf" }
    Column { width: parent.width; spacing: 7
      Caption { width: parent.width; text: view.hub.tr("providerLimits"); font.bold: true }
      Caption { objectName: "fiveHourUnavailable"; width: parent.width; visible: !view.detail || view.detail.quota.status !== "available"; text: view.hub.tr("quotaWindow5h") + ": " + view.hub.tr("quotaUnavailable"); color: view.hub.mutedInk }
      Repeater {
        model: view.detail ? view.detail.limits : []
        delegate: Column {
          required property var modelData
          width: view.width; spacing: 3
          Caption { width: parent.width; text: view.limitTitle(parent.modelData); font.bold: true }
          Caption { width: parent.width; text: view.limitValues(parent.modelData); font.features: { "tnum": 1 }; color: view.hub.mutedInk }
          Caption { width: parent.width; visible: !!parent.modelData.resetAt; text: view.hub.tr("quotaReset").arg(new Date(parent.modelData.resetAt).toLocaleString(Qt.locale(Commons.I18n.formatLocale))); font.pixelSize: 11; color: view.hub.mutedInk }
          Caption { width: parent.width; text: view.hub.tr("quotaSource").arg(parent.modelData.source); font.pixelSize: 11; color: view.hub.mutedInk }
        }
      }
      Caption { width: parent.width; visible: !view.detail || !view.detail.limits.some(function(q) { return q.window !== "5h" }); text: view.hub.tr("otherLimitsUnavailable"); color: view.hub.mutedInk; font.pixelSize: 11 }
    }
    Rectangle { width: parent.width; height: 1; color: "#22dfdfdf" }
    Column { width: parent.width; spacing: 6
      Caption { width: parent.width; text: view.hub.tr("observedTimeline"); font.bold: true }
      Caption { width: parent.width; visible: !view.detail || !view.detail.timeline.length; text: view.hub.tr("timelineUnavailable"); color: view.hub.mutedInk }
      Repeater {
        model: view.detail ? view.detail.timeline.slice().reverse() : []
        delegate: Row {
          required property var modelData
          width: view.width; spacing: 10
          Caption { width: 65; text: view.timeText(parent.modelData.at); font.pixelSize: 10; color: view.hub.mutedInk; font.features: { "tnum": 1 } }
          Caption { width: parent.width - 75; font.pixelSize: 11; text: view.phaseText(parent.modelData) + (parent.modelData.action ? " · " + parent.modelData.action : "") + (parent.modelData.tool ? " · " + parent.modelData.tool : ""); color: view.hub.mutedInk }
        }
      }
      Caption { width: parent.width; text: view.hub.tr("telemetrySource").arg(view.detail && view.detail.source ? view.detail.source : view.hub.tr("quotaUnknown")); color: view.hub.mutedInk; font.pixelSize: 10 }
    }
  }
}
