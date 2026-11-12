"""Verify island placement follows or stays fixed across connected displays."""
import json
import subprocess
import time


def call(*args):
    return subprocess.check_output(["omarchy-shell", "island", *args], text=True).strip()


def state():
    return json.loads(call("state"))


def focus(name):
    expression = "hl.dsp.focus({monitor = " + json.dumps(name) + "})"
    subprocess.run(["hyprctl", "dispatch", expression], check=True, capture_output=True)


def wait_for(predicate):
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        current = state()
        if predicate(current):
            return current
        time.sleep(.05)
    raise AssertionError("Island did not reach the expected display")


def check_layer(name):
    layers = json.loads(subprocess.check_output(["hyprctl", "layers", "-j"]))
    locations = [monitor for monitor, display in layers.items() for level in display["levels"].values()
                 for layer in level if layer["namespace"] == "dynamic-island"]
    assert locations == [name], locations


original = state()
monitors = json.loads(subprocess.check_output(["hyprctl", "monitors", "-j"]))
original_focus = next(m["name"] for m in monitors if m["focused"])
if original["expanded"] or original["pinned"] or not original["islandEnabled"] or len(original["displays"]) < 2:
    raise SystemExit("Requires a collapsed, enabled island and at least two displays")
try:
    assert call("setDisplay", "follow") == "ok"
    for name in original["displays"]:
        focus(name)
        wait_for(lambda s: s["screenName"] == name)
        check_layer(name)
    fixed = original["displays"][0]
    assert call("setDisplay", fixed) == "ok"
    for name in original["displays"]:
        focus(name)
        wait_for(lambda s: s["screenName"] == fixed and s["display"] == fixed)
        check_layer(fixed)
    assert call("setDisplay", "island-test-disconnected") != "ok"
    print("PASS: focused-display following, fixed-display placement and invalid display rejection")
finally:
    call("setDisplay", original["display"])
    focus(original_focus)
    wait_for(lambda s: s["display"] == original["display"] and s["screenName"] == original["screenName"])
