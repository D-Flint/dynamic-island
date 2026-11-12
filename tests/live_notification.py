"""Verify daemon delivery and timed expiry using one disposable notification."""
import json
import subprocess
import time
import uuid


def call(*args):
    return subprocess.check_output(["omarchy-shell", *args], text=True).strip()


def state():
    return json.loads(call("island", "state"))


def wait_for(predicate, timeout=8):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        snapshot = state()
        if predicate(snapshot):
            return snapshot
        time.sleep(.05)
    raise AssertionError("Notification state did not reach expected condition")


original = state()
if (original["expanded"] or original["hovered"] or not original["islandEnabled"]
        or original["transientNotification"] or call("notifications", "isDnd") != "off"):
    raise SystemExit("Island must be collapsed, unhovered and idle, with DND off")
title = "Island test " + uuid.uuid4().hex
try:
    subprocess.run(["notify-send", "--transient", "--app-name=Island test", title, "Test details"], check=True)
    received = wait_for(lambda s: any(n["summary"] == title for n in s["notificationItems"]))
    item = next(n for n in received["notificationItems"] if n["summary"] == title)
    assert item["transient"] and item["priority"] == "informational", item
    assert item["detail"] == "Test details", item
    assert received["transientKey"] == item["key"]
    wait_for(lambda s: not s["transientNotification"])
    print("PASS: daemon delivers transient notification text and island preview expires")
finally:
    call("notifications", "dismiss", title)
