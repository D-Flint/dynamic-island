"""Check daemon suppression with a unique transient notice; restore DND."""
import json
import subprocess
import time
import uuid


def call(*args):
    return subprocess.check_output(["omarchy-shell", *args], text=True).strip()


def state():
    return json.loads(call("island", "state"))


original = state()
original_dnd = call("notifications", "isDnd")
if (original_dnd != "off" or original["expanded"] or original["hovered"]
        or original["event"] or original["transientNotification"]):
    raise SystemExit("Requires DND off and an idle, unhovered island")
title = "Island DND test " + uuid.uuid4().hex
try:
    assert call("notifications", "setDnd", "on") == "on"
    subprocess.run(["notify-send", "--transient", "--app-name=Island test", title], check=True)
    time.sleep(1)
    snapshot = state()
    assert not any(n["summary"] == title for n in snapshot["notificationItems"]), "Suppressed notice reached island"
    assert not snapshot["transientNotification"] and not snapshot["event"]
    assert call("notifications", "isDnd") == "on"
    print("PASS: DND suppresses a transient normal notification")
finally:
    call("notifications", "setDnd", original_dnd)
    call("notifications", "dismiss", title)
    assert call("notifications", "isDnd") == original_dnd
