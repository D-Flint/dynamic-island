"""Open the two installed panels and capture their design; no test scenarios."""
import json
from pathlib import Path
import subprocess
import time


# Repository root for writing review-assets capture artifacts.
ROOT = Path(__file__).resolve().parents[1]


def ipc(*args):
    """Invoke an `omarchy-shell island` IPC subcommand and return stripped stdout."""
    return subprocess.check_output(["omarchy-shell", "island", *args], text=True).strip()


# Expand the island, pin music and agents panels, and select the primary agent if available.
ipc("expand")
ipc("pinCategory", "music")
ipc("pinCategory", "agents")
time.sleep(0.7)
snapshot = json.loads(ipc("state"))
primary = snapshot.get("agents", {}).get("primary")
if primary:
    ipc("selectAgent", primary["provider"], primary["sessionId"])
    time.sleep(0.4)
# Compute the combined bounding box across compact cluster and pinned panels, then capture it.
snapshot = json.loads(ipc("state"))
panels = snapshot["pinnedGeometry"]
monitors = json.loads(subprocess.check_output(["hyprctl", "monitors", "-j"], text=True))
display = panels["music"]["display"]
monitor = next(monitor for monitor in monitors if monitor["name"] == display)
left = min(snapshot["clusterX"], *(panel["x"] for panel in panels.values())) - 8
top = min(snapshot["clusterY"], *(panel["y"] for panel in panels.values())) - 8
right = max(snapshot["clusterX"] + snapshot["clusterWidth"], *(panel["x"] + panel["width"] for panel in panels.values())) + 8
bottom = max(panel["y"] + panel["height"] for panel in panels.values()) + 8
region = f"{int(monitor['x'] + left)},{int(monitor['y'] + top)} {int(right - left)}x{int(bottom - top)}"
filename = "pinned-session-panels.png"
subprocess.run(["grim", "-g", region, str(ROOT / "review-assets" / filename)], check=True)
# Record live geometry and state metadata for the pinned panels preview.
record = {
    "status": "design-preview-ready; detailed verification deferred",
    "uiRevision": snapshot["uiRevision"],
    "testing": "No tests, runtime test scenarios or verification/review loops. Installed, opened and captured only.",
    "capture": filename,
    "data": "Existing live sources only; no synthetic media, agent metadata or quota.",
    "geometry": panels,
    "mediaAvailable": snapshot["media"],
    "agentCount": snapshot["agentCount"],
    "finalState": "Both panels remain pinned and visible for design feedback.",
}
(ROOT / "review-assets" / "pinned-session-preview.json").write_text(json.dumps(record, indent=2) + "\n")
print(json.dumps(record, indent=2))
