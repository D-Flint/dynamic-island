"""Verify the Agents pin without altering its saved display or media playback."""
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
    end = time.monotonic() + 4
    while time.monotonic() < end:
        snapshot = state()
        if predicate(snapshot):
            return snapshot
        time.sleep(.05)
    raise AssertionError("Pin state did not reach expected condition")


# Snapshot initial state and ensure the Agents pin can be cleanly toggled and restored.
original = state()
agent_pin = original["pinnedPanels"].get("agents", {})
if (original["expanded"] or original["pinned"] or not original["islandEnabled"]
        or agent_pin.get("enabled") or agent_pin.get("display") != original["screenName"]):
    raise SystemExit("Existing pin or display preferences cannot be restored by this test")
try:
    # Verify invalid category rejection, Agents pin activation, and unpin restoration.
    assert call("pinCategory", "invalid") == "invalid category"
    assert call("pinCategory", "agents") == "ok"
    pinned = wait_for(lambda s: s["pinned"] and s["pinnedPanels"]["agents"]["enabled"])
    assert pinned["pinnedPanels"]["agents"]["display"] == original["screenName"]
    assert call("unpinCategory", "agents") == "ok"
    wait_for(lambda s: not s["pinned"] and not s["pinnedPanels"]["agents"]["enabled"] and s["expanded"])
    print("PASS: Agents panel pin, unpin and invalid category")
finally:
    # Ensure Agents is unpinned, hub collapsed, and prior cluster activity recency restored.
    if state()["pinnedPanels"].get("agents", {}).get("enabled"):
        call("unpinCategory", "agents")
    call("collapse")
    kind = original["clusterKinds"][0] if original["clusterKinds"] else ""
    if kind in ("music", "agents", "timer"):
        call("openCategory", kind)
        call("collapse")
