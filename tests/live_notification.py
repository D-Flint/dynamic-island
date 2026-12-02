"""Verify live notification delivery, closing, and compact expiry."""
import json
import subprocess
import time
import uuid


def call(*args):
    """Run an omarchy-shell IPC command and return trimmed stdout."""
    return subprocess.check_output(["omarchy-shell", *args], text=True).strip()


def state():
    """Fetch and decode the live island JSON state."""
    return json.loads(call("island", "state"))


def wait_for(predicate, timeout=8):
    """Poll island state until predicate returns truthy or time out."""
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        snapshot = state()
        if predicate(snapshot):
            return snapshot
        time.sleep(.05)
    raise AssertionError("Notification state did not reach expected condition")


# Require an idle, unhovered island with DND off and allocate unique summaries.
original = state()
if (original["expanded"] or original["hovered"] or not original["islandEnabled"]
        or original["transientNotification"] or call("notifications", "isDnd") != "off"):
    raise SystemExit("Island must be collapsed, unhovered and idle, with DND off")
title = "Island test " + uuid.uuid4().hex
urgent_titles = [f"{title} critical {i}" for i in range(2)]
try:
    # Phase 1: send a transient informational notice and confirm preview + expiry.
    subprocess.run(["notify-send", "--transient", "--app-name=Island test", title, "Test details"], check=True)
    received = wait_for(lambda s: any(n["summary"] == title for n in s["notificationItems"]))
    item = next(n for n in received["notificationItems"] if n["summary"] == title)
    assert item["transient"] and item["priority"] == "informational", item
    assert item["detail"] == "Test details", item
    assert received["transientKey"] == item["key"]
    wait_for(lambda s: not s["transientNotification"])
    print("PASS: daemon delivers transient notification text and island preview expires")

    # Phase 2: send two critical notices, collapse to dismiss the active preview,
    # and confirm the queued preview expires while both remain unacknowledged.
    for index, urgent_title in enumerate(urgent_titles):
        subprocess.run(["notify-send", "--transient", "--urgency=critical",
                        f"--app-name=Island test {index}", urgent_title, "Test details"], check=True)
        received = wait_for(lambda s: any(n["key"] == s["transientKey"] and n["summary"] == urgent_title
                                          for n in s["notificationItems"]))
        assert received["expanded"] and received["notificationCenterOpen"], received["clusterKinds"]
    active_key = received["transientKey"]
    assert call("island", "collapse") == "ok"
    collapsed = wait_for(lambda s: not s["expanded"] and s["transientTimerRunning"])
    assert collapsed["transientKey"] != active_key
    assert not next(n for n in collapsed["notificationItems"] if n["key"] == active_key)["acknowledged"]
    expired = wait_for(lambda s: not s["transientNotification"], timeout=10)
    assert "notification" not in expired["clusterKinds"]
    for urgent_title in urgent_titles:
        item = next(n for n in expired["notificationItems"] if n["summary"] == urgent_title)
        assert item["persistent"] and not item["acknowledged"], item
    print("PASS: closing clears the current critical preview, and the queued one expires with both kept in history")
finally:
    # Dismiss all test notifications created during the run.
    for notice in [*urgent_titles, title]:
        call("notifications", "dismiss", notice)
