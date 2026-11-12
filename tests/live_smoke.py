"""Exercise non-destructive island IPC paths and leave the hub collapsed."""
import json
import subprocess
import time


def call(*args):
    return subprocess.check_output(["omarchy-shell", "island", *args], text=True).strip()


def state():
    return json.loads(call("state"))


def wait_for(predicate):
    deadline = time.monotonic() + 4
    while time.monotonic() < deadline:
        snapshot = state()
        if predicate(snapshot):
            return snapshot
        time.sleep(.05)
    raise AssertionError("State did not reach expected condition")


original = state()
if original["expanded"] or not original["islandEnabled"]:
    raise SystemExit("Island is already open or disabled; leave the user's state alone")
try:
    assert call("openCategory", "invalid") == "invalid category"
    if original["media"]:
        assert call("openCategory", "music") == "ok"
        wait_for(lambda s: s["expanded"] and s["expandedCategory"] == "music")
    call("collapse")
    assert call("openCategory", "agents") == "ok"
    wait_for(lambda s: s["expanded"] and s["expandedCategory"] == "agents")
    call("collapse")
    if not original["timer"]["active"]:
        assert call("openCategory", "timer") == "invalid category"
        call("timerSetup")
        wait_for(lambda s: s["expanded"] and s["timerSetupOpen"])
        call("collapse")
    call("bell")
    wait_for(lambda s: s["expanded"] and s["notificationCenterOpen"])
    call("collapse")
    assert call("selectTab", "invalid") == "invalid tab"
    call("selectTab", "configuration")
    wait_for(lambda s: s["expanded"] and s["activeTab"] == "configuration")
    call("collapse")
    wait_for(lambda s: not s["expanded"])
    print("PASS: category validation, music and agents panels, timer setup, notification history, settings and collapse")
finally:
    call("collapse")
    # Opening activities changes recency, so restore the originally visible one.
    original_kind = original["clusterKinds"][0] if original["clusterKinds"] else ""
    if original_kind in ("music", "agents", "timer"):
        call("openCategory", original_kind)
        call("collapse")
