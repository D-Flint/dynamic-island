"""Capture Timer setup and a labelled static design sample; no timer scenarios."""
import json
from pathlib import Path
import subprocess
import tempfile
import time


from layout import PLUGIN_FILES

# Repository root and review-assets directory for timer preview artifacts.
ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "review-assets"


def ipc(*args):
    """Invoke an `omarchy-shell island` IPC subcommand and return stripped stdout."""
    return subprocess.check_output(["omarchy-shell", "island", *args], text=True).strip()


def capture_layer(namespace, destination):
    """Capture the full Hyprland layer surface matching namespace with grim."""
    layers = json.loads(subprocess.check_output(["hyprctl", "layers", "-j"], text=True))
    layer = next(layer for monitor in layers.values() for level in monitor["levels"].values()
                 for layer in level if layer["namespace"] == namespace)
    region = f"{layer['x']},{layer['y']} {layer['w']}x{layer['h']}"
    subprocess.run(["grim", "-g", region, str(destination)], check=True)


# Open live timer setup in the installed island and capture the desktop layer.
ipc("timerSetup")
time.sleep(0.8)
snapshot = json.loads(ipc("state"))
# The installed hub and both existing panels share this 620px-tall desktop region.
capture_layer("dynamic-island", ASSETS / "timer-session-desktop.png")

# Stage a temporary standalone Quickshell timer sample and capture its preview layer.
with tempfile.TemporaryDirectory(prefix="island-timer-design-") as directory:
    preview = Path(directory)
    (preview / "shell.qml").write_text((ASSETS / "timer-design/shell.qml").read_text())
    (preview / "Commons").symlink_to("/usr/share/omarchy/shell/Commons", target_is_directory=True)
    (preview / "i18n").symlink_to(ROOT / "src/i18n", target_is_directory=True)
    for name in ("TimerView.qml", "TimerCompact.qml", "IslandButton.qml"):
        (preview / name).symlink_to(PLUGIN_FILES[name])
    with (ASSETS / "timer-design-launch.log").open("w") as log:
        process = subprocess.Popen(["qs", "-p", str(preview)], stdout=log, stderr=log)
        try:
            time.sleep(1.2)
            capture_layer("dynamic-island-timer-design", ASSETS / "timer-session-sample.png")
        finally:
            process.terminate()
            process.wait(timeout=5)

# Write preview metadata summarizing both captures and deferred timer checks.
record = {
    "status": "design-preview-ready; detailed verification deferred",
    "uiRevision": snapshot["uiRevision"],
    "captures": ["timer-session-desktop.png", "timer-session-sample.png"],
    "testing": "No test runs, new tests, runtime test scenarios, or verification/review loops. Installed, opened setup, rendered a static sample and captured only.",
    "data": "Desktop uses existing live media/agent sources and the inactive local timer. The standalone paused 18:42 design sample is visibly labelled, never persisted and never started.",
    "installedTimer": snapshot["timer"],
    "pinnedGeometry": snapshot["pinnedGeometry"],
    "finalState": "Timer setup remains open with Music and Agents pinned; no real timer was started and no completion notification was sent.",
    "limitations": "Lifecycle, persistence/restart/suspend, notification delivery and DND, overflow, keyboard and multi-display acceptance remain deferred. Completion dispatch requires the shell to run; overdue timers dispatch on restoration, not while the shell is stopped.",
}
(ASSETS / "timer-session-preview.json").write_text(json.dumps(record, indent=2) + "\n")
print(json.dumps(record, indent=2))
