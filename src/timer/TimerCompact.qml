// Compact-bar timer widget showing the timer icon, remaining countdown, and quick pause/resume button.
import QtQuick
import qs.Commons

Row {
  id: view
  required property var hub
  readonly property var timer: hub.timerState
  spacing: 8
  // Timer icon and tabular countdown readout (with an auxiliary status line kept hidden in compact mode).
  Text { text: "󱎫"; textFormat: Text.PlainText; font.family: Style.font.family; font.pixelSize: 14; color: "#c1c1c1"; anchors.verticalCenter: parent.verticalCenter }
  Column { anchors.verticalCenter: parent.verticalCenter; width: parent.width - 50; spacing: 1
    Text { width: parent.width; text: view.timer.displayTime; textFormat: Text.PlainText; color: view.hub.ink; font.family: Style.font.family; font.pixelSize: 11; font.weight: Font.DemiBold; font.features: {"tnum": 1} }
    Text { visible: false; width: parent.width; text: view.timer.paused ? view.hub.tr("timerPaused") : view.timer.label || view.hub.tr("timerEndsAt").arg(view.timer.endTime); textFormat: Text.PlainText; font.family: Style.font.family; color: view.hub.mutedInk; font.pixelSize: 10; elide: Text.ElideRight }
  }
  // Inline pause/resume toggle active whenever a timer is running or paused.
  IslandButton { hub: view.hub; width: 20; height: 20; anchors.verticalCenter: parent.verticalCenter
    text: view.timer.paused ? "󰐊" : "󰏤"; accessibleName: view.hub.tr(view.timer.paused ? "timerResume" : "timerPause")
    enabled: view.timer.active
    onClicked: { if (view.timer.paused) view.timer.resume(); else view.timer.pause() }
  }
}
