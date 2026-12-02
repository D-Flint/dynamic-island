"""Test synthetic OSD messages without changing volume or brightness."""
import json
import subprocess
import time


def call(*args):
    """Run an omarchy-shell IPC command and return trimmed stdout."""
    return subprocess.check_output(["omarchy-shell", *args], text=True).strip()


def state():
    """Fetch and decode the live island JSON state."""
    return json.loads(call("island", "state"))


def wait_for(predicate, timeout=5):
    """Poll island state until predicate returns truthy or time out."""
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        current = state()
        if predicate(current):
            return current
        time.sleep(.05)
    raise AssertionError("OSD did not reach expected state")


# Require a quiet, collapsed, enabled island before injecting synthetic OSDs.
original = state()
if original["expanded"] or original["hovered"] or original["event"] or not original["islandEnabled"]:
    raise SystemExit("Island must be enabled, collapsed, unhovered and without an active event")
try:
    # Verify normal and malformed max-value OSD payloads format and expire.
    for icon, maximum, expected in (("volume-high", "100", "62%"), ("brightness", "invalid", "62%")):
        call("osd", "show", json.dumps({"icon": icon, "value": "62", "max": maximum, "duration": "1200"}))
        wait_for(lambda s: s["event"] and s["message"] == expected)
        wait_for(lambda s: not s["event"])
    # Verify opening configuration pauses OSD expiry until returning to activity.
    call("osd", "show", json.dumps({"message": "Island event before settings", "duration": "1200"}))
    wait_for(lambda s: s["event"] and s["eventTimerRunning"])
    call("island", "selectTab", "configuration")
    wait_for(lambda s: s["event"] and not s["eventTimerRunning"])
    time.sleep(1.5)
    assert state()["event"], "OSD expired while settings were open"
    call("island", "selectTab", "activity")
    wait_for(lambda s: not s["event"])
    call("island", "collapse")
    # Verify a subsequent OSD event replaces the active one and expires cleanly.
    call("osd", "show", json.dumps({"message": "Island first event", "duration": "1200"}))
    wait_for(lambda s: s["event"] and s["message"] == "Island first event")
    call("osd", "show", json.dumps({"message": "Island replacement event", "duration": "1200"}))
    wait_for(lambda s: s["event"] and s["message"] == "Island replacement event")
    wait_for(lambda s: not s["event"])
    print("PASS: OSD previews, malformed input, paused expiry, replacement and expiry")
finally:
    # Collapse the hub in case an assertion aborted mid-check.
    call("island", "collapse")
