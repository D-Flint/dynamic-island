"""Capture the installed agent design, including an explicitly synthetic preview."""
import json
import os
from pathlib import Path
import subprocess
import sys
import time

from layout import AGENTS_SOURCE

# The installed bridge also runs as a standalone script with sibling imports.
sys.path.insert(0, str(AGENTS_SOURCE))
from AgentStatus import publish, record_path, state_directory

# Repository root for locating review-assets output paths.
ROOT = Path(__file__).resolve().parents[1]

def ipc(*args):
    """Invoke an `omarchy-shell island` IPC subcommand and return stripped stdout."""
    return subprocess.check_output(['omarchy-shell', 'island', *args], text=True).strip()

def state():
    """Return the parsed JSON snapshot from `omarchy-shell island state`."""
    return json.loads(ipc('state'))

def capture(name):
    """Capture a cropped screenshot of the dynamic-island layer into review-assets."""
    snapshot = state()
    layers = json.loads(subprocess.check_output(['hyprctl', 'layers', '-j'], text=True))
    layer = next(layer for display in layers.values() for level in display['levels'].values()
                 for layer in level if layer['namespace'] == 'dynamic-island')
    path = ROOT / 'review-assets' / name
    geometry = f"{layer['x']},{layer['y']} {layer['w']}x{int(snapshot['height'] + snapshot.get('panelY', 0)) + 8}"
    subprocess.run(['grim', '-g', geometry, str(path)], check=True)
    return snapshot

# Configure the synthetic preview fixture path and initial capture metadata.
fixture = record_path(state_directory(), 'design-preview', 'session3-synthetic')
result = {'status': 'design-preview-ready; detailed acceptance deferred by user', 'uiRevision': 19}
try:
    # Capture live compact, list, and detail agent views before publishing synthetic data.
    ipc('collapse'); ipc('followAgent'); time.sleep(.4)
    result['liveCount'] = state()['agentCount']
    capture('agents-session-compact.png')
    ipc('openCategory', 'agents'); time.sleep(.7)
    result['liveList'] = capture('agents-session-list.png')['agents']
    primary = state()['agents']['primary']
    if primary:
        ipc('selectAgent', primary['provider'], primary['sessionId']); time.sleep(.4)
        capture('agents-session-detail.png')
    # Publish a temporary synthetic waiting-agent record with quota windows and capture its previews.
    publish(state_directory(), 'design-preview', 'session3-synthetic', 'waiting',
            title='Synthetic design preview — no live quota', owner_pid=os.getpid(), ttl=90,
            display={'name': 'Preview agent', 'model': 'Reported model', 'project': 'Example workspace',
                     'action': 'Waiting for approval in the agent app', 'tool': 'Test runner',
                     'limits': [{'window': '5h', 'source': 'Synthetic preview data', 'usedPercent': 31, 'remainingPercent': 69,
                                 'resetAt': '2026-11-09T20:00:00Z'},
                                {'window': 'weekly', 'source': 'Synthetic preview data', 'usedPercent': 12}]})
    time.sleep(.8)
    ipc('selectAgent', 'design-preview', 'session3-synthetic'); time.sleep(.35)
    capture('agents-session-synthetic-detail.png')
    ipc('collapse'); time.sleep(1)
    capture('agents-session-synthetic-compact.png')
    result['captures'] = ['agents-session-compact.png', 'agents-session-list.png', 'agents-session-detail.png',
                          'agents-session-synthetic-detail.png', 'agents-session-synthetic-compact.png']
finally:
    # Remove the synthetic fixture, restore follow mode and compact state, and save preview JSON.
    fixture.unlink(missing_ok=True)
    ipc('followAgent'); ipc('collapse')
(ROOT / 'review-assets/agents-session-preview.json').write_text(json.dumps(result, indent=2) + '\n')
print(json.dumps({'status': result['status'], 'liveCount': result['liveCount'], 'captures': result['captures']}, indent=2))
