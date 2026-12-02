"""Verify island placement follows or stays fixed across connected displays."""
import json
import subprocess
import time


def call(*args):
    """Run an island IPC subcommand and return its trimmed stdout."""
    return subprocess.check_output(["omarchy-shell", "island", *args], text=True).strip()


def state():
    """Fetch and decode the live island JSON state."""
    return json.loads(call("state"))


def focus(name):
    """Focus the named Hyprland monitor output."""
    expression = "hl.dsp.focus({monitor = " + json.dumps(name) + "})"
    subprocess.run(["hyprctl", "dispatch", expression], check=True, capture_output=True)


def wait_for(predicate):
    """Poll island state until predicate holds or raise on timeout."""
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        current = state()
        if predicate(current):
            return current
        time.sleep(.05)
    raise AssertionError("Island did not reach the expected display")


def check_layer(name):
    """Assert the dynamic-island layer exists solely on the target monitor."""
    layers = json.loads(subprocess.check_output(["hyprctl", "layers", "-j"]))
    locations = [monitor for monitor, display in layers.items() for level in display["levels"].values()
                 for layer in level if layer["namespace"] == "dynamic-island"]
    assert locations == [name], locations


# Snapshot initial display preference and focused monitor; require >=2 displays.
original = state()
monitors = json.loads(subprocess.check_output(["hyprctl", "monitors", "-j"]))
original_focus = next(m["name"] for m in monitors if m["focused"])
if original["expanded"] or original["pinned"] or not original["islandEnabled"] or len(original["displays"]) < 2:
    raise SystemExit("Requires a collapsed, enabled island and at least two displays")
try:
    # Verify follow-focus mode moves both state and Wayland layer with focus.
    assert call("setDisplay", "follow") == "ok"
    for name in original["displays"]:
        focus(name)
        wait_for(lambda s: s["screenName"] == name)
        check_layer(name)
    # Verify fixed-display mode pins the island on one output across focus changes.
    fixed = original["displays"][0]
    assert call("setDisplay", fixed) == "ok"
    for name in original["displays"]:
        focus(name)
        wait_for(lambda s: s["screenName"] == fixed and s["display"] == fixed)
        check_layer(fixed)
    # Verify disconnected display names are rejected cleanly.
    assert call("setDisplay", "island-test-disconnected") != "ok"
    print("PASS: focused-display following, fixed-display placement and invalid display rejection")
finally:
    # Restore original display setting and monitor focus before exiting.
    call("setDisplay", original["display"])
    focus(original_focus)
    wait_for(lambda s: s["display"] == original["display"] and s["screenName"] == original["screenName"])
