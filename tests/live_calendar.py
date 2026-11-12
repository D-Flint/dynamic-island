"""Check clock IPC opens and closes the actual calendar shell layer."""
import json
import subprocess
import time


def layers():
    data = json.loads(subprocess.check_output(["hyprctl", "layers", "-j"]))
    return [(display, layer["namespace"]) for display, info in data.items()
            for level in info["levels"].values() for layer in level]


def wait_for(predicate):
    deadline = time.monotonic() + 4
    while time.monotonic() < deadline:
        if predicate(layers()):
            return
        time.sleep(.05)
    raise AssertionError("Calendar layer did not reach expected state")


def calendar_present(snapshot):
    return any(namespace == "omarchy-keyboard-panel" for _, namespace in snapshot)


if calendar_present(layers()):
    raise SystemExit("A keyboard panel is already open")
try:
    subprocess.run(["omarchy-shell", "omarchy.clock", "open"], check=True, capture_output=True)
    wait_for(calendar_present)
    subprocess.run(["omarchy-shell", "omarchy.clock", "close"], check=True, capture_output=True)
    wait_for(lambda current: not calendar_present(current))
    print("PASS: clock IPC opens and closes the calendar layer")
finally:
    subprocess.run(["omarchy-shell", "omarchy.clock", "close"], check=True, capture_output=True)
