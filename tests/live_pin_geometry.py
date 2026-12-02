"""Exercise Agents panel drag, resize and docking, restoring saved geometry."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time

# Test root and persisted island preferences path for exact pin-geometry restore.
BASE = Path(__file__).resolve().parent
PREFS = Path.home() / ".local/state/omarchy/island.json"


def call(*args):
    """Run an island IPC subcommand and return trimmed stdout."""
    return subprocess.check_output(["omarchy-shell", "island", *args], text=True).strip()


def state():
    """Fetch and decode the live island JSON state."""
    return json.loads(call("state"))


def wait_for(predicate):
    """Poll island state until predicate returns truthy or time out."""
    end = time.monotonic() + 5
    while time.monotonic() < end:
        snapshot = state()
        if predicate(snapshot):
            return snapshot
        time.sleep(.05)
    raise AssertionError("Pinned panel did not reach expected geometry")


# Snapshot initial island state, saved Agents pin config, monitors, and cursor.
original = state()
saved_pin = original["pinnedPanels"].get("agents")
if (original["expanded"] or original["pinned"] or not original["islandEnabled"] or not saved_pin
        or saved_pin.get("enabled") or saved_pin.get("display") != original["screenName"]):
    raise SystemExit("Cannot safely restore existing pinned-panel state")
monitors = json.loads(subprocess.check_output(["hyprctl", "monitors", "-j"]))
monitor = next(m for m in monitors if m["name"] == original["screenName"])
cursor = json.loads(subprocess.check_output(["hyprctl", "cursorpos", "-j"]))
width = max(m["x"] + round((m["height"] if m["transform"] % 2 else m["width"]) / m["scale"]) for m in monitors)
height = max(m["y"] + round((m["width"] if m["transform"] % 2 else m["height"]) / m["scale"]) for m in monitors)
pointer = None
modified = False
try:
    # Compile and launch the Wayland virtual pointer helper for drag/click gestures.
    with tempfile.TemporaryDirectory(prefix="island-pointer-") as tmp:
        directory = Path(tmp)
        xml = BASE / "layout/virtual-pointer.xml"
        subprocess.run(["wayland-scanner", "client-header", str(xml), str(directory / "pointer-protocol.h")], check=True)
        subprocess.run(["wayland-scanner", "private-code", str(xml), str(directory / "pointer-protocol.c")], check=True)
        subprocess.run(["cc", "-w", "-I" + tmp, str(BASE / "layout/pointer.c"), str(directory / "pointer-protocol.c"), "-lwayland-client", "-o", str(directory / "pointer")], check=True)
        pointer = subprocess.Popen([str(directory / "pointer"), str(width), str(height)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)

        def send(command):
            """Send one pointer command, await acknowledgement, and allow UI settle."""
            pointer.stdin.write(command + "\n"); pointer.stdin.flush()
            assert pointer.stdout.readline().strip() == "ok"
            time.sleep(.08)

        def move(x, y):
            """Move the virtual pointer to monitor-local coordinates (x, y)."""
            send(f"m {int(monitor['x'] + x)} {int(monitor['y'] + y)}")

        def drag(x, y, dx, dy):
            """Press, step across 5 segments by (dx, dy), and release."""
            move(x, y); send("b 1")
            for i in range(1, 6):
                move(x + dx * i / 5, y + dy * i / 5)
            send("b 0")

        def click(x, y):
            """Click at monitor-local coordinates (x, y)."""
            move(x, y); send("b 1"); send("b 0")

        # Phase 1: pin Agents, drag titlebar to move, and drag corner handle to shrink.
        modified = True
        assert call("pinCategory", "agents") == "ok"
        geometry = wait_for(lambda s: s["pinnedGeometry"]["agents"]["shown"])["pinnedGeometry"]["agents"]
        drag(geometry["x"] + 60, geometry["y"] + 25, -100, 50)
        moved = wait_for(lambda s: s["pinnedGeometry"]["agents"]["x"] < geometry["x"] - 50)["pinnedGeometry"]["agents"]
        assert moved["y"] > geometry["y"] + 20
        drag(moved["x"] + moved["width"] - 15, moved["y"] + moved["height"] - 15, -60, -60)
        resized = wait_for(lambda s: s["pinnedGeometry"]["agents"]["width"] < moved["width"] - 30)["pinnedGeometry"]["agents"]
        assert resized["height"] < moved["height"] - 30
        # Phase 2: cycle dock-left, dock-right, and free-float toolbar buttons.
        click(resized["x"] + 40, resized["y"] + 64)
        left = wait_for(lambda s: s["pinnedGeometry"]["agents"]["dock"] == "left" and s["pinnedGeometry"]["agents"]["x"] == 8)["pinnedGeometry"]["agents"]
        button_width = (left["width"] - 44) / 4
        click(left["x"] + 16 + 2 * (button_width + 4) + button_width / 2, left["y"] + 64)
        right = wait_for(lambda s: s["pinnedGeometry"]["agents"]["dock"] == "right")["pinnedGeometry"]["agents"]
        screen_width = (monitor["height"] if monitor["transform"] % 2 else monitor["width"]) / monitor["scale"]
        assert abs(right["x"] + right["width"] - (screen_width - 8)) < 1
        click(right["x"] + 16 + (button_width + 4) + button_width / 2, right["y"] + 64)
        floating = wait_for(lambda s: s["pinnedGeometry"]["agents"]["dock"] == "free")["pinnedGeometry"]["agents"]
        # Phase 3: focus panel for keyboard move/resize, then switch display if >1 exist.
        call("openCategory", "agents")
        time.sleep(.4)
        subprocess.run(["wtype", "-k", "Left"], check=True)
        moved_again = wait_for(lambda s: s["pinnedGeometry"]["agents"]["x"] <= floating["x"] - 15)["pinnedGeometry"]["agents"]
        subprocess.run(["wtype", "-M", "shift", "-k", "Tab", "-m", "shift", "-k", "Left"], check=True)
        wait_for(lambda s: s["pinnedGeometry"]["agents"]["width"] <= moved_again["width"] - 15)
        moved_again = state()["pinnedGeometry"]["agents"]
        button_width = (moved_again["width"] - 44) / 4
        displays = state()["displays"]
        others = [name for name in displays if name != original["screenName"]]
        if others:
            click(moved_again["x"] + 16 + 3 * (button_width + 4) + button_width / 2, moved_again["y"] + 64)
            time.sleep(.3)
            click(moved_again["x"] + 80, moved_again["y"] + 169 + displays.index(others[0]) * 40)
            wait_for(lambda s: s["pinnedGeometry"]["agents"]["display"] == others[0] and s["pinnedPanels"]["agents"]["display"] == others[0])
        print("PASS: pinned Agents panel drag, resize, docking, float, keyboard move/resize and display selection" if others else
              "PASS: pinned Agents panel drag, resize, docking, float and keyboard move/resize; display selection skipped (one display)")
finally:
    # Restore cursor, unpin/collapse, atomically restore saved pin prefs, and restore recency.
    if pointer:
        try:
            pointer.stdin.write(f"m {cursor['x']} {cursor['y']}\n"); pointer.stdin.flush(); pointer.stdout.readline()
        finally:
            pointer.stdin.close(); pointer.wait(timeout=3)
    if modified:
        if state()["pinnedPanels"].get("agents", {}).get("enabled"):
            call("unpinCategory", "agents")
        call("collapse")
        time.sleep(.3)
        current = state()["pinnedPanels"]["agents"]
        saved = json.loads(PREFS.read_text())
        if saved.get("pinnedPanels", {}).get("agents") != current:
            raise RuntimeError("Panel preferences changed concurrently; refusing to overwrite them")
        saved["pinnedPanels"]["agents"] = saved_pin
        temporary = PREFS.with_name(PREFS.name + ".geometry-test")
        temporary.write_text(json.dumps(saved) + "\n")
        os.replace(temporary, PREFS)
        wait_for(lambda s: s["pinnedPanels"].get("agents") == saved_pin)
        kind = original["clusterKinds"][0] if original["clusterKinds"] else ""
        if kind in ("music", "agents", "timer"):
            call("openCategory", kind); call("collapse")
