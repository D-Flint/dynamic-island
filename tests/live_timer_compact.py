"""Exercise the real compact timer, leaving an originally absent timer file absent."""
import json
from pathlib import Path
import subprocess
import tempfile
import time

# Test root and persistent timer state file expected absent before/after test.
BASE = Path(__file__).resolve().parent
TIMER_FILE = Path.home() / ".local/state/omarchy/island-timer.json"


def call(*args):
    """Run an island IPC subcommand and return trimmed stdout."""
    return subprocess.check_output(["omarchy-shell", "island", *args], text=True).strip()


def state():
    """Fetch and decode the live island JSON state."""
    return json.loads(call("state"))


def wait_for(predicate, timeout=5):
    """Poll island state until predicate returns truthy or time out."""
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        snapshot = state()
        if predicate(snapshot):
            return snapshot
        time.sleep(.05)
    raise AssertionError("Timer state did not reach expected condition")


# Snapshot island, monitor geometry, and cursor; require idle state and no timer file.
original = state()
if (original["expanded"] or not original["islandEnabled"]
        or original["timer"]["phase"] != "idle" or TIMER_FILE.exists()):
    raise SystemExit("Requires an idle island and an originally absent timer state file")
monitors = json.loads(subprocess.check_output(["hyprctl", "monitors", "-j"]))
monitor = next(m for m in monitors if m["name"] == original["screenName"])
cursor = json.loads(subprocess.check_output(["hyprctl", "cursorpos", "-j"]))
if (monitor["x"] + original["clusterX"] <= cursor["x"] <= monitor["x"] + original["clusterX"] + original["clusterWidth"]
        and monitor["y"] + original["clusterY"] <= cursor["y"] <= monitor["y"] + original["clusterY"] + original["compactHeight"]):
    raise SystemExit("Pointer is over the island")
width = max(m["x"] + round((m["height"] if m["transform"] % 2 else m["width"]) / m["scale"]) for m in monitors)
height = max(m["y"] + round((m["width"] if m["transform"] % 2 else m["height"]) / m["scale"]) for m in monitors)
pointer = None
started = False
try:
    # Build and launch the Wayland virtual pointer helper for real compact clicks.
    with tempfile.TemporaryDirectory(prefix="island-timer-pointer-") as tmp:
        directory = Path(tmp)
        xml = BASE / "layout/virtual-pointer.xml"
        subprocess.run(["wayland-scanner", "client-header", str(xml), str(directory / "pointer-protocol.h")], check=True)
        subprocess.run(["wayland-scanner", "private-code", str(xml), str(directory / "pointer-protocol.c")], check=True)
        subprocess.run(["cc", "-w", "-I" + tmp, str(BASE / "layout/pointer.c"), str(directory / "pointer-protocol.c"), "-lwayland-client", "-o", str(directory / "pointer")], check=True)
        pointer = subprocess.Popen([str(directory / "pointer"), str(width), str(height)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)

        def send(command):
            """Send one virtual-pointer command and wait for its ack."""
            pointer.stdin.write(command + "\n"); pointer.stdin.flush()
            assert pointer.stdout.readline().strip() == "ok"

        def click(x, y):
            """Click at monitor-local (x, y), then park cursor back to avoid hover."""
            send(f"m {int(monitor['x'] + x)} {int(monitor['y'] + y)}")
            send("b 1"); send("b 0")
            send(f"m {cursor['x']} {cursor['y']}")

        # Start a timer via setup view, collapse, and locate the compact pause/resume button.
        call("timerSetup")
        setup = wait_for(lambda s: s["timerSetupOpen"] and abs(s["height"] - s["targetHeight"]) < .1)
        click(setup["panelX"] + setup["width"] / 2, setup["panelY"] + setup["height"] - 111)
        started = True
        wait_for(lambda s: s["timer"]["phase"] == "running")
        call("collapse")
        compact = wait_for(lambda s: not s["expanded"] and s["morph"] == 0 and "timer" in s["clusterKinds"])
        providers = {a["provider"] for a in compact["agents"]["agents"] if a["phase"] != "offline" and a["provider"]}
        count = min(len(providers), 3)
        indicator = count * 38 + max(0, count - 1) * 8 + (26 if len(providers) > 3 else 0) + 16 if count else 0
        x = compact["clusterX"] + compact["clusterWidth"] - 22 - indicator
        y = compact["clusterY"] + compact["compactHeight"] / 2
        # Click compact timer button to pause, verify countdown halts, then click to resume.
        click(x, y)
        paused = wait_for(lambda s: s["timer"]["phase"] == "paused")
        remaining = paused["timer"]["remainingSeconds"]
        time.sleep(1)
        assert state()["timer"]["remainingSeconds"] == remaining
        click(x, y)
        wait_for(lambda s: s["timer"]["phase"] == "running")
        print("PASS: compact timer pauses and resumes the real countdown")
finally:
    # Stop the active timer, close the pointer, remove idle timer state, and restore recency.
    if pointer and started and state()["timer"]["active"]:
        call("openCategory", "timer")
        expanded = wait_for(lambda s: s["expanded"] and s["expandedCategory"] == "timer" and abs(s["height"] - s["targetHeight"]) < .1)
        click(expanded["panelX"] + expanded["width"] * .75, expanded["panelY"] + expanded["height"] - 111)
        wait_for(lambda s: not s["timer"]["active"])
    if pointer:
        pointer.stdin.close(); pointer.wait(timeout=3)
    call("collapse")
    if started and TIMER_FILE.exists():
        saved = json.loads(TIMER_FILE.read_text())
        if saved.get("phase") != "idle" or saved.get("minutes") != original["timer"]["minutes"] or saved.get("label") != "":
            raise RuntimeError("Timer changed unexpectedly; refusing to remove its state")
        TIMER_FILE.unlink()
    kind = original["clusterKinds"][0] if original["clusterKinds"] else ""
    if kind in ("music", "agents", "timer"):
        call("openCategory", kind); call("collapse")
