"""Verify Globe and Weather visibility across a physical and a virtual output.

Requires both widgets in the centerEnd bar section and Weather configured.
"""
import json
from pathlib import Path
import subprocess

from live_bar_controls import focus, ipc, state, wait_for


WIDGETS = ("d-flint.island-elsewhen", "d-flint.island-weather")
VIRTUAL_OUTPUT = "island-bar-test"


def monitors():
    return json.loads(subprocess.check_output(["hyprctl", "monitors", "-j"]))


def output(action):
    args = ["headless", VIRTUAL_OUTPUT] if action == "create" else [VIRTUAL_OUTPUT]
    subprocess.run(["hyprctl", "output", action, *args], check=True, capture_output=True)


def check_widgets(hidden_on):
    displays = monitors()
    centers = {m["name"]: (m["height"] if m["transform"] % 2 else m["width"]) / m["scale"] / 2
               for m in displays}
    expected = {name: {widget: name != hidden_on for widget in WIDGETS} for name in centers}

    def matches():
        # Geometry uses output-local coordinates. The differently sized outputs
        # have distinct centers, with both widgets immediately beside the clock.
        actual = {name: {} for name in centers}
        for slot in json.loads(ipc("shell", "debugBarGeometry")):
            if slot["id"] not in WIDGETS:
                continue
            screen = min(centers, key=lambda name: abs(slot["x"] - centers[name]))
            if slot["id"] in actual[screen]:
                return False
            actual[screen][slot["id"]] = slot["itemVisible"] and slot["visible"] and slot["width"] > 0
            if not expected[screen][slot["id"]] and slot["width"] != 0:
                return False
        return actual == expected

    wait_for(matches, f"Expected hidden on {hidden_on}, with both widgets visible on other outputs")
    print(f"PASS: Globe and Weather hidden on {hidden_on or 'no output'}", flush=True)


def set_display(name):
    assert ipc("island", "setDisplay", name) == "ok"


def set_enabled(enabled):
    if state()["islandEnabled"] != enabled:
        assert ipc("island", "keyboard") == "ok"
    wait_for(lambda: state()["islandEnabled"] == enabled, "Island visibility did not change")


def main():
    original = state()
    connected = monitors()
    if len(connected) != 1 or connected[0]["name"] == VIRTUAL_OUTPUT:
        raise SystemExit("Start with one physical output for this test")
    physical = connected[0]["name"]
    if original["expanded"] or original["pinned"]:
        raise SystemExit("Close island panels before running this test")
    preferences = Path.home() / ".local/state/omarchy/island.json"
    saved_preferences = preferences.read_bytes() if preferences.exists() else None

    def check_screen(name):
        wait_for(lambda: state()["screenName"] == name, f"Island did not move to {name}")
        check_widgets(name)

    try:
        set_enabled(False)
        check_widgets(None)
        set_enabled(True)
        check_screen(physical)

        output("create")
        wait_for(lambda: len(monitors()) == 2, "Virtual output did not connect")
        set_display(physical)
        focus(VIRTUAL_OUTPUT)
        check_screen(physical)
        set_display("follow")
        check_screen(VIRTUAL_OUTPUT)
        focus(physical)
        check_screen(physical)

        set_display(VIRTUAL_OUTPUT)
        check_screen(VIRTUAL_OUTPUT)
        set_enabled(False)
        check_widgets(None)
        set_enabled(True)
        check_screen(VIRTUAL_OUTPUT)
        output("remove")
        wait_for(lambda: len(monitors()) == 1, "Virtual output did not disconnect")
        check_screen(physical)
    finally:
        if any(m["name"] == VIRTUAL_OUTPUT for m in monitors()):
            output("remove")
        focus(physical)
        # The IPC setter only accepts connected outputs. Restore the saved
        # file so an originally disconnected preference can also come back.
        if saved_preferences is None:
            set_display(original["display"])
            set_enabled(original["islandEnabled"])
            preferences.unlink(missing_ok=True)
        else:
            preferences.write_bytes(saved_preferences)
        wait_for(lambda: (state()["display"], state()["islandEnabled"]) ==
                 (original["display"], original["islandEnabled"]), "Island preferences were not restored")


if __name__ == "__main__":
    main()
