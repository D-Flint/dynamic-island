"""Check reversible island settings while preserving the user's choices."""
import json
import subprocess
import time


def call(*args):
    """Run an island IPC subcommand and return trimmed stdout."""
    return subprocess.check_output(["omarchy-shell", "island", *args], text=True).strip()


def state():
    """Fetch and decode the live island JSON state."""
    return json.loads(call("state"))


def wait_for(predicate):
    """Poll island state until predicate returns truthy or time out."""
    deadline = time.monotonic() + 4
    while time.monotonic() < deadline:
        snapshot = state()
        if predicate(snapshot):
            return snapshot
        time.sleep(.05)
    raise AssertionError("Setting did not reach expected state")


# Snapshot initial style and layout preferences before applying reversible changes.
original = state()
if original["expanded"] or not original["islandEnabled"]:
    raise SystemExit("Island must be collapsed and enabled")
layout = {"placement": original["placement"], "preferredCategory": original["preferredCategory"],
          "categoryOrder": original["categoryOrder"], "userOrdered": original["userOrdered"],
          "compactWidth": original["compactWidthLimit"]}
try:
    # Exercise style toggle, invalid IPC rejections, and layout placement/width updates.
    alternate = "notch" if original["style"] == "island" else "island"
    assert call("setStyle", alternate) == "ok"
    wait_for(lambda s: s["style"] == alternate and s["topRadius"] == (0 if alternate == "notch" else 18))
    assert call("setStyle", "not-a-style") != "ok"
    assert state()["style"] == alternate
    assert call("setDisplay", "not-a-display") != "ok"
    assert state()["display"] == original["display"]
    assert call("setLayout", json.dumps({"placement": "left", "compactWidth": 320})) == "ok"
    wait_for(lambda s: s["placement"] == "left" and s["compactWidthLimit"] == 320)
    assert call("setLayout", "{") == "invalid layout"
    print("PASS: appearance, invalid inputs, placement and compact width")
finally:
    # Restore original layout, style, and collapsed hub state, then wait to settle.
    call("setLayout", json.dumps(layout))
    call("setStyle", original["style"])
    call("collapse")
    wait_for(lambda s: s["style"] == original["style"] and s["placement"] == original["placement"]
             and s["compactWidthLimit"] == original["compactWidthLimit"])
