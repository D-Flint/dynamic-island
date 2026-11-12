"""Check visualizer process lifecycle without sending media transport commands."""
import json
import subprocess
import time


def call(*args):
    return subprocess.check_output(["omarchy-shell", "island", *args], text=True).strip()


def state():
    return json.loads(call("state"))


def running():
    result = subprocess.run(["pgrep", "-f", "[p]ython3 -u .*/d-flint.osd/AudioLevels.py"], capture_output=True)
    return result.returncode == 0


def wait_for(predicate):
    end = time.monotonic() + 5
    while time.monotonic() < end:
        if predicate():
            return
        time.sleep(.1)
    raise AssertionError("Visualizer lifecycle did not reach expected state")


original = state()
if original["expanded"] or not original["playing"] or original["reduceMotion"] or "music" not in original["clusterKinds"]:
    raise SystemExit("Requires an already-playing, visible compact player with motion enabled")
try:
    wait_for(running)
    call("openCategory", "agents")
    wait_for(lambda: not running())
    call("openCategory", "music")
    call("collapse")
    wait_for(running)
    print("PASS: audio monitor stops when compact music is hidden and restarts when shown")
finally:
    call("openCategory", "music")
    call("collapse")
