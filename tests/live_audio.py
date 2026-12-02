"""Check visualizer process lifecycle without sending media transport commands.

Verifies on the live desktop that `AudioLevels.py` starts and stops with
compact music visibility and `reduceMotion`, then restores original settings.
"""
import json
import subprocess
import time


def call(*args):
    """Invoke `omarchy-shell island` IPC and return trimmed stdout."""
    return subprocess.check_output(["omarchy-shell", "island", *args], text=True).strip()


def state():
    """Return the current parsed JSON snapshot from `omarchy-shell island state`."""
    return json.loads(call("state"))


def running():
    """Return whether the installed `AudioLevels.py` helper process is alive."""
    result = subprocess.run(["pgrep", "-f", "[p]ython3 -u .*/d-flint.osd/AudioLevels.py"], capture_output=True)
    return result.returncode == 0


def wait_for(predicate):
    """Poll `predicate()` until true or raise AssertionError after 5 seconds."""
    end = time.monotonic() + 5
    while time.monotonic() < end:
        if predicate():
            return
        time.sleep(.1)
    raise AssertionError("Visualizer lifecycle did not reach expected state")


# Require an already-playing collapsed compact music view with motion enabled.
original = state()
if original["expanded"] or not original["playing"] or original["reduceMotion"] or "music" not in original["clusterKinds"]:
    raise SystemExit("Requires an already-playing, visible compact player with motion enabled")
try:
    # Verify AudioLevels.py tracks compact music visibility and reduceMotion.
    wait_for(running)
    call("openCategory", "agents")
    wait_for(lambda: not running())
    call("openCategory", "music")
    call("collapse")
    wait_for(running)
    assert call("setLayout", json.dumps({"reduceMotion": True})) == "ok"
    wait_for(lambda: state()["reduceMotion"] and not running())
    assert call("setLayout", json.dumps({"reduceMotion": False})) == "ok"
    wait_for(lambda: not state()["reduceMotion"] and running())
    print("PASS: audio monitoring follows compact visibility and reduced motion")
finally:
    # Restore motion and return the compact island to the music view.
    call("setLayout", json.dumps({"reduceMotion": False}))
    call("openCategory", "music")
    call("collapse")
