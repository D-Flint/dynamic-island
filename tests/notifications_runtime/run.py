"""Exercise the real shell and daemon models together on a private D-Bus.

Verifies DND quiet-burst coalescing, persistent read-flag updates, and
syncHistory() idempotency across 50 repeated calls without rendering a live
desktop overlay or touching user state.
"""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

project = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(project))
from tools.layout import copy_plugin

with tempfile.TemporaryDirectory(prefix="island-notify-private-") as directory:
    # Stage isolated shell and notification daemon sources with redirected state
    # paths and a stubbed AgentStatus helper so nothing touches user state.
    base = Path(directory)
    fixture = base / "fixture"
    state = base / "state"
    state.mkdir()
    (state / "island.json").write_text('{"islandEnabled":true}\n')
    copy_plugin(fixture, include_helpers=False)
    for name in ("Osd.qml", "TimerState.qml", "NotificationState.qml", "IslandPreferences.qml"):
        path = fixture / name
        path.write_text(path.read_text().replace('Quickshell.env("HOME") + "/.local/state/omarchy/', f'"{state}/'))
    # Keep the staged island logically enabled without placing a second pill
    # on the user's desktop or reading live agent reports.
    osd = fixture / "Osd.qml"
    osd.write_text(osd.read_text().replace("requestedVisible: root.islandEnabled", "requestedVisible: false"))
    (fixture / "AgentStatus.py").write_text("import time\ntime.sleep(20)\n")
    # Stage the installed notification plugin and point Service.qml at the temp
    # state directory, alongside shared shell modules and a private session bus.
    daemon = base / "daemon"
    shutil.copytree(Path.home() / ".config/omarchy/plugins/d-flint.notifications", daemon)
    daemon_source = (project / "src/notifications/Notifications.qml").read_text()
    (daemon / "Service.qml").write_text(daemon_source.replace('Quickshell.env("HOME") + "/.local/state/omarchy/', f'"{state}/'))
    (base / "Commons").symlink_to("/usr/share/omarchy/shell/Commons")
    (base / "Ui").symlink_to("/usr/share/omarchy/shell/Ui")
    bus = base / "dbus.conf"
    bus.write_text(f"""<busconfig><type>session</type><listen>unix:path={base}/session-bus</listen>
    <auth>EXTERNAL</auth><policy context="default"><allow own="*"/><allow send_destination="*"/>
    <allow receive_sender="*"/></policy></busconfig>""")
    # Write the QML harness mounting Osd and Notifications.Service together to
    # assert single-publication quiet bursts, markRead, and stable syncHistory.
    config = base / "shell.qml"
    config.write_text('''import QtQuick
import Quickshell
import qs.Commons
import "fixture" as Island
import "daemon" as Notifications

ShellRoot {
  property int step: 0
  // Count actual shell publications across the daemon push and IPC read.
  property int publications: 0
  property double started: Date.now()
  Island.Osd { id: island }
  Connections {
    target: island.notificationState
    function onQueueChanged() { publications++ }
  }
  Notifications.Service { id: daemon }
  Timer {
    running: true; repeat: true; interval: 30
    onTriggered: {
      try {
        if (Date.now() - started > 5000) throw new Error("Timed out at step " + step)
        if (!island.preferencesReady || !daemon.historyLoaded || !daemon.liveLoaded || !daemon.quietLoaded) return
        if (step === 0) {
          publications = 0
          daemon.setDoNotDisturb(true)
          var now = Date.now() / 1000
          for (var i = 0; i < 40; i++)
            daemon.storeRecord({key: "test-" + i, app: "Fixture", summary: "Notice " + i, bodyLine: "Synthetic body", urgency: 1, ts: now + i / 10000}, "quiet")
          step = 1
        } else if (step === 1) {
          var state = island.notificationState
          if (state.queue.length !== 40) return
          if (publications !== 1 || !state.quiet || state.transientActive)
            throw new Error("Quiet burst publications=" + publications)
          var persistedKey = state.queue[0].key
          state.markRead(persistedKey)
          if (state.unreadCount !== 39) throw new Error("Read flag absent")
          var previousQueue = state.queue
          var previousCache = daemon.islandHistoryCache
          for (var n = 0; n < 50; n++) state.syncHistory()
          if (state.queue !== previousQueue || daemon.islandHistoryCache !== previousCache || publications !== 2)
            throw new Error("Unchanged history republished or rebuilt")
          console.log("PRIVATE_NOTIFICATION_PASS quiet burst, read flag, 50 stable requests")
          stop()
          Qt.quit()
        }
      } catch (error) { stop(); console.error(error); Qt.exit(1) }
    }
  }
}''')
    runtime = Path(os.environ["XDG_RUNTIME_DIR"])
    # Run Quickshell on the private D-Bus with the host Wayland display and
    # verify the harness prints PRIVATE_NOTIFICATION_PASS.
    wayland = runtime / os.environ["WAYLAND_DISPLAY"]
    env = {**os.environ, "WAYLAND_DISPLAY": str(wayland), "XDG_RUNTIME_DIR": directory}
    result = subprocess.run(
        ["dbus-run-session", f"--config-file={bus}", "--", "qs", "-p", str(config), "--no-color"],
        env=env, capture_output=True, text=True, timeout=12,
    )
    log = result.stdout + result.stderr
    if result.returncode or "PRIVATE_NOTIFICATION_PASS" not in log:
        raise AssertionError(log)
    print(next(line for line in log.splitlines() if "PRIVATE_NOTIFICATION_PASS" in line))
