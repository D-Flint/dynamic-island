"""Open and capture the installed notification design; no validation scenarios."""
import json
from pathlib import Path
import subprocess
import time

# Repository root for locating the review-assets directory.
ROOT = Path(__file__).resolve().parents[1]

def ipc(*args):
    """Invoke an `omarchy-shell island` IPC subcommand and return stripped stdout."""
    return subprocess.check_output(['omarchy-shell', 'island', *args], text=True).strip()

def capture(name):
    """Capture a cropped screenshot of the dynamic-island layer into review-assets."""
    snapshot = json.loads(ipc('state'))
    layers = json.loads(subprocess.check_output(['hyprctl', 'layers', '-j'], text=True))
    layer = next(layer for display in layers.values() for level in display['levels'].values()
                 for layer in level if layer['namespace'] == 'dynamic-island')
    geometry = f"{layer['x']},{layer['y']} {layer['w']}x{int(snapshot['height'] + snapshot.get('panelY', 0)) + 8}"
    subprocess.run(['grim', '-g', geometry, str(ROOT / 'review-assets' / name)], check=True)
    return snapshot

# Initialize preview metadata and capture compact plus notification-history views.
result = {'status': 'design-preview-ready; detailed verification deferred', 'uiRevision': 20,
          'testing': 'No tests or runtime validation scenarios run; installed, opened and captured only.'}
try:
    ipc('collapse'); time.sleep(.6)
    capture('notifications-session-compact.png')
    ipc('bell'); time.sleep(.7)
    snapshot = capture('notifications-session-history.png')
    result['historyItems'] = len(snapshot.get('notificationItems', []))
    result['captures'] = ['notifications-session-compact.png', 'notifications-session-history.png']
finally:
    # Collapse the island and persist preview capture metadata.
    ipc('collapse')
(ROOT / 'review-assets/notifications-session-preview.json').write_text(json.dumps(result, indent=2) + '\n')
print(json.dumps(result, indent=2))
