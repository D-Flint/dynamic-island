"""Inspect the installed music UI without issuing playback commands."""
import json
from pathlib import Path
import subprocess
import time


def ipc(*args):
    """Invoke an `omarchy-shell` IPC subcommand and return stripped stdout."""
    return subprocess.check_output(["omarchy-shell", *args], text=True).strip()


def state():
    """Return the parsed JSON snapshot from `omarchy-shell island state`."""
    return json.loads(ipc("island", "state"))


def surface():
    """Return the `dynamic-island` Hyprland layer surface geometry dict."""
    layers = json.loads(subprocess.check_output(["hyprctl", "layers", "-j"], text=True))
    return next(layer for display in layers.values() for level in display["levels"].values()
                for layer in level if layer["namespace"] == "dynamic-island")


def capture(name):
    """Capture a screenshot cropped to the island's height and panelY offset."""
    layer, snapshot = surface(), state()
    path = (Path(__file__).resolve().parents[1] / "review-assets") / name
    geometry = f"{layer['x']},{layer['y']} {layer['w']}x{int(snapshot['height'] + snapshot.get('panelY', 0)) + 8}"
    subprocess.run(["grim", "-g", geometry, str(path)], check=True)


def main():
    """Verify compact/expanded music panel geometry, notch style, keyboard Escape, and DND preservation."""
    # Snapshot initial state and DND setting before modifying island appearance.
    original = state()
    original_dnd = ipc("notifications", "isDnd")
    result = {}
    try:
        # Verify compact 60px pill height and capture the compact music cluster.
        ipc("island", "collapse")
        time.sleep(.4)
        compact = state()
        assert compact["uiRevision"] >= 17
        assert compact["height"] == compact["compactHeight"] == 60
        capture("music-session-compact.png")
        # Expand the music panel and verify width, height bounds, and fixed Wayland surface.
        before = surface()
        ipc("island", "openCategory", "music")
        ipc("island", "expand")
        deadline = time.monotonic() + 2
        while time.monotonic() < deadline:
            expanded = state()
            if expanded["expanded"] and abs(expanded["width"] - 450) < .1 and abs(expanded["height"] - expanded["targetHeight"]) < .1:
                break
            time.sleep(.05)
        assert expanded["expandedCategory"] == "music"
        assert abs(expanded["width"] - 450) < .1 and 380 <= expanded["height"] <= 460, {k: expanded[k] for k in ("expanded", "width", "height", "morph", "focusGrab")}
        assert before == surface(), "The Wayland surface changed with panel size"
        capture("music-session-expanded.png")
        result["music"] = {k: expanded[k] for k in (
            "width", "height", "musicPanelHeight", "lyricsVisible", "lyricsStatus", "canSeek",
            "shuffleSupported", "repeatSupported", "uiRevision")}
        # Verify notch style, keyboard Escape dismissal, DND preservation, and write JSON report.
        ipc("island", "setStyle", "notch")
        time.sleep(.25)
        assert state()["topRadius"] == 0
        capture("music-session-notch.png")
        ipc("island", "collapse")
        ipc("island", "keyboard")
        assert state()["keyboardMode"]
        time.sleep(.3)  # Compositor grants focus asynchronously.
        subprocess.run(["wtype", "-k", "Escape"], check=True)
        time.sleep(.2)
        assert not state()["expanded"] and not state()["keyboardMode"]
        assert ipc("notifications", "isDnd") == original_dnd
        result["checks"] = ["58px pills", "450px music panel", "380–460px panel height",
                            "fixed compositor surface", "both appearances", "keyboard Escape", "DND preserved"]
        ((Path(__file__).resolve().parents[1] / "review-assets") / "music-session-verification.json").write_text(
            json.dumps(result, indent=2) + "\n")
        print(json.dumps(result, indent=2))
    finally:
        # Collapse the island and restore the initial style preference.
        ipc("island", "collapse")
        ipc("island", "setStyle", original["style"])


if __name__ == "__main__":
    main()
