"""Exercise real Wayland output removal without disconnecting physical displays.

Stages DisplayWindow and IslandPreferences in a temporary Quickshell against a
live Hyprland headless output, verifying disconnect/reconnect mapping, late
compositor close recovery, and disabled-window behavior.
"""
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import time


ROOT = Path(__file__).resolve().parents[2]
OUTPUT = "island-recovery-test"


def command(*args):
    """Run a command synchronously and return its stripped stdout."""
    return subprocess.check_output(args, text=True).strip()


def wait_for(read, predicate):
    """Poll `read()` until `predicate(value)` holds or a 6s deadline expires."""
    deadline = time.monotonic() + 6
    while time.monotonic() < deadline:
        value = read()
        if predicate(value):
            return value
        time.sleep(.05)
    raise AssertionError(value)


# Ensure the virtual test output is absent and remember initial focus for cleanup.
monitors = json.loads(command("hyprctl", "monitors", "-j"))
assert OUTPUT not in [m["name"] for m in monitors], "Test output already exists"
original_focus = next(m["name"] for m in monitors if m["focused"])
checks = []
with tempfile.TemporaryDirectory(prefix="island-display-test-") as tmp:
    # Stage DisplayWindow and IslandPreferences against an isolated state file
    # targeting the virtual output, plus a two-window ShellRoot IPC probe.
    base = Path(tmp)
    state_dir = base / "state"
    state_dir.mkdir()
    (state_dir / "island.json").write_text(json.dumps({"display": OUTPUT}) + "\n")
    shutil.copy2(ROOT / "src/display/DisplayWindow.qml", base / "DisplayWindow.qml")
    prefs_source = (ROOT / "src/settings/IslandPreferences.qml").read_text()
    (base / "IslandPreferences.qml").write_text(
        prefs_source.replace('Quickshell.env("HOME") + "/.local/state/omarchy/', f'"{state_dir}/')
    )
    (base / "shell.qml").write_text('''import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
ShellRoot {
  id: root
  property bool enabled: true
  property var selected: prefs.selectedScreen
  IslandPreferences {
    id: prefs
    connectedScreens: Quickshell.screens
  }
  DisplayWindow {
    id: main
    outputScreen: root.selected; requestedVisible: root.enabled
    implicitWidth: 8; implicitHeight: 8; color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "island-recovery-main"
    mask: Region {}
  }
  DisplayWindow {
    id: pin
    outputScreen: root.selected; requestedVisible: root.enabled
    implicitWidth: 8; implicitHeight: 8; color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "island-recovery-pin"
    mask: Region {}
  }
  IpcHandler {
    target: "probe"
    function enable(value: bool): void { root.enabled = value }
    function close(): void { main.visible = false; main.closed(); pin.visible = false; pin.closed() }
    function state(): string { return JSON.stringify({
      selected: root.selected ? root.selected.name : "",
      main: main.visible, pin: pin.visible,
      mainBacking: main.backingWindowVisible, pinBacking: pin.backingWindowVisible
    }) }
  }
}''')
    log = (base / "log").open("w+")
    # Start the probe Quickshell instance and define IPC/layer inspection helpers.
    process = subprocess.Popen(["qs", "-p", str(base), "--no-color"], stdout=log, stderr=subprocess.STDOUT)

    def ipc(method, *args):
        return command("qs", "ipc", "-p", str(base), "call", "probe", method, *args)

    def state():
        if process.poll() is not None:
            log.seek(0)
            raise RuntimeError(log.read())
        try:
            return json.loads(ipc("state"))
        except subprocess.CalledProcessError:
            return {}

    def layers():
        data = json.loads(command("hyprctl", "layers", "-j"))
        return {layer["namespace"]: name for name, display in data.items()
                for level in display["levels"].values() for layer in level
                if layer["namespace"].startswith("island-recovery-")}

    try:
        # Verify hotplug surface migration across two create/remove cycles, late
        # close recovery on fallback, and hidden-window suppression after close.
        wait_for(state, lambda s: s.get("mainBacking") and s.get("pinBacking"))
        for cycle in range(2):
            command("hyprctl", "output", "create", "headless", OUTPUT)
            wait_for(state, lambda s: s.get("selected") == OUTPUT and s.get("mainBacking") and s.get("pinBacking"))
            wait_for(layers, lambda s: s == {"island-recovery-main": OUTPUT, "island-recovery-pin": OUTPUT})
            command("hyprctl", "output", "remove", OUTPUT)
            wait_for(state, lambda s: s.get("selected") != OUTPUT and s.get("mainBacking") and s.get("pinBacking"))
            wait_for(layers, lambda s: len(s) == 2 and OUTPUT not in s.values())
            checks.append(f"disconnect/reconnect cycle {cycle + 1}: both surfaces mapped on fallback")
        ipc("close")
        wait_for(state, lambda s: s.get("main") and s.get("pin"))
        checks.append("late compositor close recovers even after fallback selection")
        ipc("enable", "false")
        ipc("close")
        time.sleep(.3)
        assert not state()["main"] and not state()["pin"], state()
        ipc("enable", "true")
        wait_for(state, lambda s: s.get("mainBacking") and s.get("pinBacking"))
        checks.append("hidden windows stay hidden after close and can be enabled again")
        errors = []
    finally:
        # Tear down the probe shell, clean up any remaining virtual output,
        # restore original monitor focus, and assert no QML errors occurred.
        process.terminate()
        process.wait(timeout=5)
        if OUTPUT in [m["name"] for m in json.loads(command("hyprctl", "monitors", "-j"))]:
            command("hyprctl", "output", "remove", OUTPUT)
        command("hyprctl", "dispatch", "hl.dsp.focus({monitor = " + json.dumps(original_focus) + "})")
        log.seek(0)
        # A binding loop during output removal can hide the replacement surface.
        errors = [line for line in log.read().splitlines() if any(e in line for e in ("ERROR", "ReferenceError", "TypeError", "Binding loop"))]
        assert not errors, errors

(ROOT / "review-assets/display-recovery-verification.json").write_text(json.dumps({
    "checks": checks,
    "limitations": ["Virtual output removal exercises compositor hotplug; physical cable reconnection was not performed."],
}, indent=2) + "\n")
print("PASS:", "; ".join(checks))
