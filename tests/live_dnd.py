"""Check daemon suppression with a unique transient notice; restore DND."""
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


# Snapshot initial DND and island state; generate unique per-run alert titles.
original = state()
original_dnd = call("notifications", "isDnd")
if (original_dnd != "off" or original["expanded"] or original["hovered"]
        or original["event"] or original["transientNotification"]):
    raise SystemExit("Requires DND off and an idle, unhovered island")
title = "Island DND test " + uuid.uuid4().hex
after_title = "Island DND off test " + uuid.uuid4().hex
critical_title = "Island DND critical test " + uuid.uuid4().hex
critical_key = None
try:
    # Enable DND and verify ordinary transient notices are suppressed from the island.
    assert call("notifications", "setDnd", "on") == "on"
    subprocess.run(["notify-send", "--transient", "--app-name=Island test", title], check=True)
    time.sleep(1)
    snapshot = state()
    assert not any(n["summary"] == title for n in snapshot["notificationItems"]), "Suppressed notice reached island"
    assert not snapshot["transientNotification"] and not snapshot["event"]
    assert call("notifications", "isDnd") == "on"
    # Opening history synchronizes the island's quiet-state indicator.
    call("island", "bell")
    assert state()["notificationQuiet"]
    call("island", "collapse")
    # The daemon intentionally admits critical alerts from notify-send in DND.
    subprocess.run(["notify-send", "--transient", "--urgency=critical", "--app-name=notify-send", critical_title], check=True)
    deadline = time.monotonic() + 3
    while time.monotonic() < deadline:
        snapshot = state()
        matches = [n for n in snapshot["notificationItems"] if n["summary"] == critical_title]
        if matches and snapshot["transientKey"] == matches[0]["key"]:
            critical_key = matches[0]["key"]
            break
        time.sleep(.05)
    else:
        raise AssertionError("Daemon-approved critical notification did not appear during DND")
    # Replace just the test notice with an expiring notice so cleanup can finish it.
    call("island", "ingestNotification", json.dumps({"key": critical_key, "summary": critical_title + " cleanup",
                                                       "app": "Island test", "priority": "informational", "transient": True}))
    call("island", "collapse")
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline and state()["transientKey"] == critical_key:
        time.sleep(.05)
    assert state()["transientKey"] != critical_key
    # Turn DND off and verify transient notification previews resume normally.
    assert call("notifications", "setDnd", "off") == "off"
    subprocess.run(["notify-send", "--transient", "--app-name=Island test", after_title], check=True)
    deadline = time.monotonic() + 3
    while time.monotonic() < deadline:
        snapshot = state()
        if snapshot["transientNotification"] and any(n["summary"] == after_title and n["key"] == snapshot["transientKey"] for n in snapshot["notificationItems"]):
            break
        time.sleep(.05)
    else:
        raise AssertionError("Notification after DND was disabled did not show a preview")
    print("PASS: DND suppression, daemon-approved critical exception and previews after DND")
finally:
    # Restore DND, dismiss test notifications, and re-sync quiet state via the bell.
    call("notifications", "setDnd", original_dnd)
    snapshot = state()
    active = next((n for n in snapshot["notificationItems"]
                   if n["summary"] == critical_title and n["key"] == snapshot["transientKey"]), None)
    if active:
        call("island", "ingestNotification", json.dumps({"key": active["key"], "summary": critical_title + " cleanup",
                                                           "app": "Island test", "priority": "informational", "transient": True}))
    call("notifications", "dismiss", title)
    call("notifications", "dismiss", after_title)
    call("notifications", "dismiss", critical_title)
    call("island", "collapse")
    call("island", "bell")
    call("island", "collapse")
    assert call("notifications", "isDnd") == original_dnd
