"""Review Agents with live telemetry and clearly labelled, temporary edge fixtures.

Run after installing the current source, in the desktop session. Captures only the
island region, saves a short silent recording from actual compositor frames, and
restores layout, appearance, following, inspection and pointer. Does not ask agents
to execute work, send notifications, or change provider decisions.
"""
from datetime import datetime, timezone
import json
from pathlib import Path
import subprocess
import tempfile
import threading
import sys
import time

from layout import AGENTS_SOURCE

# The installed bridge also runs as a standalone script with sibling imports.
sys.path.insert(0, str(AGENTS_SOURCE))
from AgentStatus import publish, record_path, state_directory
import verify_layout as desktop

# Repository root and review output directory for captured screenshots and JSON reports.
BASE = Path(__file__).resolve().parents[1]
EVIDENCE = BASE / "review-assets"


def call(*args):
    """Run an `omarchy-shell island` IPC subcommand and return stripped output."""
    return subprocess.check_output(["omarchy-shell", "island", *args], text=True).strip()


def state():
    """Return the parsed JSON snapshot of the live island state."""
    return json.loads(call("state"))


def settled():
    """Poll until the expanded panel finishes animating to its target width and height."""
    end = time.monotonic() + 4
    while time.monotonic() < end:
        snapshot = state()
        if snapshot["expanded"] and abs(snapshot["height"] - snapshot["targetHeight"]) < .2 and abs(snapshot["width"] - snapshot["targetWidth"]) < .2:
            return snapshot
        time.sleep(.04)
    raise AssertionError("Panel did not settle")


def layer():
    """Locate the main `dynamic-island` Hyprland layer surface (excluding screen-sized pinned surfaces)."""
    layers = json.loads(subprocess.check_output(["hyprctl", "layers", "-j"]))
    # The main window keeps a fixed 620px surface; pinned surfaces are screen-sized.
    return next(item for display in layers.values() for level in display["levels"].values()
                for item in level if item["namespace"] == "dynamic-island" and item["h"] <= 620)


def geometry(snapshot, margin=4):
    """Build a padded `grim` capture region covering the expanded panel or compact cluster."""
    window = layer()
    expanded = snapshot["expanded"]
    x = snapshot["panelX"] if expanded else snapshot["clusterX"]
    y = snapshot["panelY"] if expanded else snapshot["clusterY"]
    return f'{int(window["x"] + x - margin)},{max(0, int(window["y"] + y - margin))} {int(snapshot["width"] + 2 * margin)}x{int(snapshot["height"] + 2 * margin)}'


def capture(name):
    """Wait for settled geometry when expanded and capture a cropped screenshot into EVIDENCE."""
    snapshot = settled() if state()["expanded"] else state()
    subprocess.run(["grim", "-g", geometry(snapshot), str(EVIDENCE / name)], check=True)
    return snapshot


def build_pointer(directory):
    """Compile the virtual Wayland pointer helper and launch it sized to monitor bounds."""
    protocol = BASE / "tests/layout/virtual-pointer.xml"
    subprocess.run(["wayland-scanner", "client-header", str(protocol), str(directory / "pointer-protocol.h")], check=True)
    subprocess.run(["wayland-scanner", "private-code", str(protocol), str(directory / "pointer-protocol.c")], check=True)
    subprocess.run(["cc", "-w", "-I" + str(directory), str(BASE / "tests/layout/pointer.c"), str(directory / "pointer-protocol.c"), "-lwayland-client", "-o", str(directory / "pointer")], check=True)
    monitors = json.loads(subprocess.check_output(["hyprctl", "monitors", "-j"]))
    width = max(m["x"] + round((m["height"] if m["transform"] % 2 else m["width"]) / m["scale"]) for m in monitors)
    height = max(m["y"] + round((m["width"] if m["transform"] % 2 else m["height"]) / m["scale"]) for m in monitors)
    desktop.POINTER = subprocess.Popen([str(directory / "pointer"), str(width), str(height)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)


def main():
    """Run live and synthetic Agents verification, click-through probes, and navigation recording."""
    # Verify expected UI revision and snapshot existing preferences, cursor, and fixture paths.
    original = state()
    assert original["uiRevision"] == 34, "Install the current Agents source first"
    preferences_path = Path.home() / ".local/state/omarchy/island.json"
    original_preferences = preferences_path.read_bytes() if preferences_path.exists() else None
    original_pointer = json.loads(subprocess.check_output(["hyprctl", "cursorpos", "-j"]))
    fixtures = [("codex", "agents-redesign-synthetic-a"), ("codex", "agents-redesign-synthetic-b"), ("design-preview", "agents-redesign-synthetic-other")]
    paths = [record_path(state_directory(), *identity) for identity in fixtures]
    assert not any(p.exists() for p in paths), "Review fixture already exists"
    report = {"uiRevision": 34, "live": {}, "checks": [], "captures": [], "limitations": []}
    temp = tempfile.TemporaryDirectory(prefix="agents-review-")
    directory = Path(temp.name)
    stop = threading.Event()
    recorder = None
    probe = None
    try:
        # Build the virtual pointer and launch a transparent Top-layer probe to verify input masking.
        build_pointer(directory)
        probe_dir = directory / "probe"; probe_dir.mkdir()
        (probe_dir / "shell.qml").write_text('''import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
PanelWindow {
  id: probe
  anchors { top: true; left: true; right: true }
  implicitHeight: 620
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "agents-input-probe"
  WlrLayershell.layer: WlrLayer.Top
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  property int presses: 0
  MouseArea { anchors.fill: parent; onPressed: probe.presses++ }
  IpcHandler { target: "probe"; function count(): string { return String(probe.presses) } }
}
''')
        probe = subprocess.Popen(["qs", "-p", str(probe_dir)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        def press_count():
            return int(subprocess.check_output(["qs", "ipc", "-p", str(probe_dir), "call", "probe", "count"], text=True))
        time.sleep(.7)
        assert press_count() == 0
        desktop.move(50, 600)
        call("collapse"); call("followAgent"); call("clearAgentInspection")
        if original["pinnedGeometry"]["agents"]["shown"]:
            call("unpinCategory", "agents")
        call("setLayout", json.dumps({"reduceMotion": False, "preferredCategory": "agents", "compactWidth": 360}))
        # Verify overview/detail captures, fixed layer geometry, compact width, and click-through in both styles.
        for appearance in ("island", "notch"):
            call("setStyle", appearance); call("agentList"); call("openCategory", "agents")
            snapshot = settled()
            fixed = layer()
            path = f"agents-redesign-live-{appearance}-overview.png"
            capture(path); report["captures"].append(path)
            primary = snapshot["agents"]["primary"]
            if primary:
                call("selectAgent", primary["provider"], primary["sessionId"])
                settled()
                path = f"agents-redesign-live-{appearance}-detail.png"
                capture(path); report["captures"].append(path)
            assert (layer()["w"], layer()["h"]) == (fixed["w"], fixed["h"])
            report["checks"].append(appearance + ": fixed compositor geometry across overview/detail")
            call("collapse"); time.sleep(.3)
            snapshot = state()
            assert snapshot["clusterWidth"] <= 360
            path = f"agents-redesign-live-{appearance}-compact.png"
            capture(path); report["captures"].append(path)
            # A transparent probe on the Top layer receives clicks only when
            # the island's Overlay input mask allows them through.
            window = layer(); before = press_count()
            desktop.click(window["x"] + snapshot["clusterX"] + snapshot["clusterWidth"] / 2,
                          window["y"] + snapshot["clusterY"] + snapshot["compactHeight"] / 2)
            assert press_count() == before, "Pill click leaked through"
            call("collapse"); desktop.move(window["x"] + 20, window["y"] + 400); time.sleep(.3)
            desktop.click(window["x"] + 20, window["y"] + 400)
            assert press_count() == before + 1, "Transparent margin intercepted input"
            report["checks"].append(appearance + ": actual click-through to a lower-layer probe; pill input remains contained")
        report["live"] = {"count": state()["agentCount"], "capacities": state()["agents"]["capacities"]}
        # Publish synthetic multi-provider agent fixtures to verify capacity selection, follow vs inspect, and pin/motion options.
        now = time.time()
        stamp = lambda seconds: datetime.fromtimestamp(seconds, timezone.utc).isoformat()
        for index, (provider, session) in enumerate(fixtures):
            publish(state_directory(), provider, session, "waiting" if index == 0 else "working" if index == 1 else "error", ttl=180,
                    display={"name": "Synthetic agent" if index < 2 else "Synthetic edge cases", "action": "SYNTHETIC review fixture · no provider action", "activity": "executing", "limits": [
                        {"window": "5h", "source": "SYNTHETIC capacity fixture", "usedPercent": 31 + index * 11, "observedAt": stamp(now + index), "resetAt": stamp(now + 7200)},
                        {"window": "weekly", "source": "SYNTHETIC remaining-only legacy fixture", "remainingPercent": 22},
                        {"window": "daily", "source": "SYNTHETIC expired fixture", "usedPercent": 90, "observedAt": stamp(now - 60), "resetAt": stamp(now - 1)}]})
        time.sleep(.8)
        snapshot = state()
        codex = next(p for p in snapshot["agents"]["capacities"] if p["provider"] == "codex")
        assert codex["sessionCount"] >= 2
        assert codex["windows"][0]["usedPercent"] == 42
        assert codex["windows"][2]["status"] == "awaiting"
        report["checks"].append("Synthetic: newest provider/window report selected intact, remaining-only legacy report and expired report remain honest")
        call("setStyle", "island"); call("agentList"); call("openCategory", "agents")
        capture("agents-redesign-SYNTHETIC-overview.png"); report["captures"].append("agents-redesign-SYNTHETIC-overview.png")
        call("followSession", *fixtures[0]); call("selectAgent", *fixtures[1])
        assert state()["agents"]["primary"]["sessionId"] == fixtures[0][1]
        assert state()["agentDetail"]["sessionId"] == fixtures[1][1]
        report["checks"].append("Inspection does not change explicit following")
        capture("agents-redesign-SYNTHETIC-detail.png"); report["captures"].append("agents-redesign-SYNTHETIC-detail.png")
        paths[0].unlink(); paths[1].unlink(); time.sleep(.7)
        assert state()["agents"]["primary"]["missing"]
        assert state()["agentDetail"]["missing"]
        report["checks"].append("Missing inspected and followed identities are preserved independently")
        call("followAgent"); call("agentList")
        call("setLayout", json.dumps({"reduceMotion": True, "compactWidth": 320}))
        assert not state()["motionEnabled"]
        call("collapse"); time.sleep(.2)
        assert state()["clusterWidth"] <= 320
        report["checks"].append("Reduced motion and 320px compact layout")
        call("setLayout", json.dumps({"reduceMotion": False, "compactWidth": 360}))
        call("pinCategory", "agents"); time.sleep(.3)
        assert state()["pinnedGeometry"]["agents"]["shown"]
        call("unpinCategory", "agents")
        report["checks"].append("Explicit panel pin/unpin is independent of following")
        for path in paths: path.unlink(missing_ok=True)
        time.sleep(.7)
        # Capture a 20fps compositor recording while driving list/detail navigation with real pointer clicks.
        call("agentList"); call("openCategory", "agents")
        snapshot = settled()
        record_geometry = geometry(snapshot)
        frames = directory / "frames"; frames.mkdir()
        def record():
            start = time.monotonic()
            for frame in range(100):
                if stop.is_set(): break
                subprocess.run(["grim", "-g", record_geometry, str(frames / f"{frame:04d}.png")], check=True, stdout=subprocess.DEVNULL)
                stop.wait(max(0, start + (frame + 1) / 20 - time.monotonic()))
        recorder = threading.Thread(target=record)
        recorder.start(); time.sleep(.3)
        primary = snapshot["agents"]["primary"]
        if primary:
            # Actual pointer activation exercises the content fade and rapid reversal.
            # The row's location is derived from its QML geometry via IPC.
            def activate(kind):
                current = state(); window = layer()
                target = next(t for t in current["agentNavigation"] if t["kind"] == kind)
                origin = current["agentNavigationOrigin"]
                desktop.click(window["x"] + current["panelX"] + origin["x"] + target["x"] + target["width"] / 2,
                              window["y"] + current["panelY"] + origin["y"] + target["y"] + target["height"] / 2)
            for _ in range(3):
                activate("session"); assert state()["agentsView"] == "detail"; time.sleep(.15)
                activate("back"); assert state()["agentsView"] == "list"; time.sleep(.15)
        time.sleep(.4); stop.set(); recorder.join()
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-framerate", "20", "-i", str(frames / "%04d.png"), "-vf", "pad=ceil(iw/2)*2:ceil(ih/2)*2", "-c:v", "libx264", "-pix_fmt", "yuv420p", str(EVIDENCE / "agents-redesign-navigation.mp4")], check=True)
        report["recording"] = "agents-redesign-navigation.mp4"
        report["limitations"].append("Recording uses real compositor frames at 20fps with actual pointer navigation; rapid interruption, focus restoration and hidden loops are additionally covered by Qt tests.")
    finally:
        # Tear down probe/recorder, delete synthetic fixtures, restore island state/preferences/pointer, and save report.
        stop.set()
        if probe:
            probe.terminate(); probe.wait()
        if recorder: recorder.join()
        for path in paths: path.unlink(missing_ok=True)
        call("followSession", *original["followedAgentKey"].split("\0", 1)) if original.get("followedAgentKey") else call("followAgent")
        call("selectAgent", *original["selectedAgentKey"].split("\0", 1)) if original.get("selectedAgentKey") else call("clearAgentInspection")
        call("agentList"); call("collapse")
        call("setStyle", original["style"])
        call("setLayout", json.dumps({"reduceMotion": original["reduceMotion"], "preferredCategory": original["preferredCategory"], "compactWidth": original["compactWidthLimit"]}))
        if original["pinnedGeometry"]["agents"]["shown"]: call("pinCategory", "agents")
        # Restore disabled panel geometry/display preferences too, not just the
        # visible layout. FileView reloads this local preference file.
        time.sleep(.1)
        if original_preferences is not None:
            with tempfile.NamedTemporaryFile(dir=preferences_path.parent, prefix=".agents-review-", delete=False) as saved:
                saved.write(original_preferences)
                replacement = Path(saved.name)
            replacement.replace(preferences_path)
        else:
            preferences_path.unlink(missing_ok=True)
        if desktop.POINTER:
            desktop.move(original_pointer["x"], original_pointer["y"])
            desktop.POINTER.terminate(); desktop.POINTER.wait()
        temp.cleanup()
        (EVIDENCE / "agents-redesign-verification.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
