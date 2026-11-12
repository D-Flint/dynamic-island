"""Test synthetic OSD messages without changing volume or brightness."""
import json
import subprocess
import time


def call(*args):
    return subprocess.check_output(["omarchy-shell", *args], text=True).strip()


def state():
    return json.loads(call("island", "state"))


def wait_for(predicate, timeout=5):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        current = state()
        if predicate(current):
            return current
        time.sleep(.05)
    raise AssertionError("OSD did not reach expected state")


original = state()
if original["expanded"] or original["hovered"] or original["event"] or not original["islandEnabled"]:
    raise SystemExit("Island must be enabled, collapsed, unhovered and without an active event")
try:
    for icon, maximum, expected in (("volume-high", "100", "62%"), ("brightness", "invalid", "62%")):
        call("osd", "show", json.dumps({"icon": icon, "value": "62", "max": maximum, "duration": "1200"}))
        wait_for(lambda s: s["event"] and s["message"] == expected)
        wait_for(lambda s: not s["event"])
    print("PASS: live volume and brightness OSDs, malformed maximum fallback and expiry")
finally:
    call("island", "collapse")
