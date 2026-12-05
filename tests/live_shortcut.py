"""Exercise the configured hide/show binding and restore enabled state."""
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
    end = time.monotonic() + 5
    while time.monotonic() < end:
        current = state()
        if predicate(current):
            return current
        time.sleep(.05)
    raise AssertionError("Shortcut did not reach expected state")


# Verify preconditions and confirm Hyprland's active binding matches island config.
original = state()
if not original["islandEnabled"] or original["expanded"] or original["pinned"]:
    raise SystemExit("Requires the island enabled, collapsed and unpinned")
modifiers = {"SUPER + ALT + I": "alt", "SUPER + CTRL + I": "ctrl"}
if original["shortcut"] not in modifiers:
    raise SystemExit("Island shortcut is disabled or unrecognized")
bindings = json.loads(subprocess.check_output(["hyprctl", "binds", "-j"]))
mask = 72 if modifiers[original["shortcut"]] == "alt" else 68
matches = [b for b in bindings if b.get("modmask") == mask and str(b.get("key", "")).upper() == "I"]
# Hyprland 0.57.2 reports Lua exec binds as "HL.Dispatcher(exec_cmd)" rather than "__lua".
if len(matches) != 1 or not (matches[0].get("arg") == "omarchy-shell island keyboard" or
                             (matches[0].get("dispatcher") in ("__lua", "HL.Dispatcher(exec_cmd)")
                              and matches[0].get("description") == "Dynamic Island keyboard controls")):
    raise SystemExit("Configured compositor binding does not match the island shortcut")


def shortcut():
    """Inject the configured Super+modifier+I shortcut through Wayland wtype."""
    modifier = modifiers[original["shortcut"]]
    subprocess.run(["wtype", "-M", "logo", "-M", modifier, "-k", "i", "-m", modifier, "-m", "logo"], check=True)


try:
    # Toggle the island off then back on via real keyboard shortcut events.
    shortcut()
    wait_for(lambda s: not s["islandEnabled"] and not s["expanded"])
    shortcut()
    wait_for(lambda s: s["islandEnabled"] and not s["expanded"] and not s["pinned"])
    print("PASS: configured keyboard shortcut hides and restores the island")
finally:
    # Re-enable the island via IPC if left hidden, then collapse the hub.
    if not state()["islandEnabled"]:
        call("keyboard")
        wait_for(lambda s: s["islandEnabled"])
    call("collapse")
