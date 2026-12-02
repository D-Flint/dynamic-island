"""Check compact resizing and expanded geometry in an isolated Quickshell.

Verifies animated compact width transitions across clock/agent changes,
centered compact alignment, expanded clock header fit, and fixed 440px
expanded view widths in both island and notch appearances.
"""

import os
from pathlib import Path
import subprocess
import tempfile
import sys


ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.layout import copy_plugin

with tempfile.TemporaryDirectory(prefix="island-compact-") as directory:
    # Stage an isolated plugin copy with redirected state paths and a silent
    # AgentStatus stub so desktop files and live agents cannot interfere.
    base = Path(directory)
    fixture = base / "fixture"
    # Stage the install's QML and resources, leaving helpers isolated from the desktop.
    copy_plugin(fixture, include_helpers=False)
    state = base / "state"
    state.mkdir()
    (state / "island.json").write_text('{"islandEnabled":false}\n')
    for name in ("Osd.qml", "TimerState.qml", "NotificationState.qml", "IslandPreferences.qml"):
        path = fixture / name
        path.write_text(path.read_text().replace(
            'Quickshell.env("HOME") + "/.local/state/omarchy/', f'"{state}/'))
    (fixture / "AgentStatus.py").write_text("import time\ntime.sleep(15)\n")
    (base / "Commons").symlink_to("/usr/share/omarchy/shell/Commons")
    # Write a self-contained ShellRoot harness that drives compact resizes and
    # asserts expanded header/view geometry in both island and notch styles.
    config = base / "shell.qml"
    config.write_text('''import QtQuick
import Quickshell
import qs.Commons
import "fixture" as Plugin

ShellRoot {
  Plugin.Osd { id: island; barClockLabel: "0" }
  TextMetrics {
    id: clockLabelMetrics
    text: "Wednesday 30 September 11:59 PM"
    font.family: Style.font.family
    font.pixelSize: 10
  }
  Timer {
    running: true; repeat: true; interval: 16
    readonly property var appearances: ["island", "notch"]
    readonly property string longLabel: "A longer synthetic clock label ".repeat(12)
    readonly property var steps: [
      {kind: "clock", label: longLabel},
      {kind: "clock", label: "0"},
      {kind: "clock", label: longLabel},
      {kind: "agents", label: longLabel},
      {kind: "clock", label: "0"}
    ]
    property int appearanceIndex: 0
    property int stepIndex: -1
    property int intermediateFrames: 0
    property real startWidth: 0
    function checkClockHeader() {
      island.barClockLabel = clockLabelMetrics.text
      if (!island.openCategory("music")) throw new Error("Could not open the music view")
      const expanded = JSON.parse(IpcRegistry.call("island", "state", []).output)
      const clockLabelWidth = expanded.targetWidth - 144 - island.inset * 2 - 12
      if (clockLabelWidth < clockLabelMetrics.advanceWidth - 0.01)
        throw new Error("Expanded header clips the clock: " + clockLabelWidth + "px available")
      island.close()
    }
    function checkExpandedWidth() {
      island.barClockLabel = longLabel
      island.withoutPanelMotion(() => {
        const views = [
          ["agents", () => island.openCategory("agents")],
          ["music", () => island.openCategory("music")],
          ["hardware", () => island.openCategory("hardware")],
          ["configuration", () => island.selectTab("configuration")],
          ["notifications", () => island.bell()],
          ["timer", () => island.openTimerSetup()],
          ["overflow", () => island.openOverflow()]
        ]
        for (const [view, open] of views) {
          open()
          const expanded = JSON.parse(IpcRegistry.call("island", "state", []).output)
          if (!expanded.expanded || expanded.contentView !== view || expanded.width !== 440 || expanded.targetWidth !== 440)
            throw new Error(view + " should open at 440px, got " + expanded.contentView + " at " + expanded.width + "px")
        }
        island.close()
      })
    }
    onTriggered: {
      if (!island.preferencesReady) return
      try {
        const geometry = JSON.parse(IpcRegistry.call("island", "state", []).output)
        const width = geometry.clusterWidth
        const kind = geometry.clusterKinds[0]
        const targetWidth = geometry.compactWidths[kind]
        const center = geometry.clusterX + width / 2
        if (geometry.expanded) throw new Error("Expected compact mode")
        if (Math.abs(center - geometry.surfaceWidth / 2) > 0.5) throw new Error("Compact center drifted: " + center)
        if (!geometry.motionEnabled) throw new Error("Enable shell motion to run this check")
        if (stepIndex >= 0) {
          if (kind !== steps[stepIndex].kind) throw new Error("Unexpected activity: " + kind)
          if (Math.abs(width - targetWidth) >= 0.01) {
            if (width > Math.min(startWidth, targetWidth) && width < Math.max(startWidth, targetWidth)) intermediateFrames++
            return
          }
          if (intermediateFrames < 2) throw new Error("Expected intermediate widths at step " + stepIndex)
        }
        if (++stepIndex === steps.length) {
          checkClockHeader()
          checkExpandedWidth()
          console.log("COMPACT_RESIZE_PASS " + island.appearance)
          if (++appearanceIndex === appearances.length) { stop(); Qt.quit(); return }
          stepIndex = 0
        }
        const step = steps[stepIndex]
        startWidth = width; intermediateFrames = 0
        island.setStyle(appearances[appearanceIndex])
        island.barClockLabel = step.label
        island.agentSnapshots = step.kind === "agents" ? [{provider: "codex", providerLabel: "Synthetic Codex",
          sessionId: "compact-width-test", phase: "working"}] : []
      } catch (error) { stop(); console.error(error); Qt.exit(1) }
    }
  }
}''')
    runtime = Path(os.environ["XDG_RUNTIME_DIR"])
    # Forward the host Wayland display into a private XDG_RUNTIME_DIR and run
    # Quickshell on an isolated session bus without desktop portal services.
    wayland = runtime / os.environ["WAYLAND_DISPLAY"]
    env = dict(os.environ, WAYLAND_DISPLAY=str(wayland), XDG_RUNTIME_DIR=directory)
    # No service directories: the private bus must not start desktop portals.
    bus_config = base / "dbus.conf"
    bus_config.write_text(f'''<busconfig>
  <type>session</type>
  <listen>unix:path={base / "session-bus"}</listen>
  <auth>EXTERNAL</auth>
  <policy context="default">
    <allow own="*"/>
    <allow send_destination="*"/>
    <allow receive_sender="*"/>
  </policy>
</busconfig>''')
    result = subprocess.run(["dbus-run-session", f"--config-file={bus_config}", "--",
                             "qs", "-p", str(config), "--no-color"],
                            env=env, capture_output=True, text=True, timeout=10)
    output = result.stdout + result.stderr
    if result.returncode or not all(f"COMPACT_RESIZE_PASS {style}" in output for style in ("island", "notch")):
        raise AssertionError(output)
    print("PASS: compact resizing, expanded clock fit, and fixed 440px width in both appearances")
