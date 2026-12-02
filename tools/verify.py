"""Check the installed island through the live shell IPC; restore DND after checks."""
import json
import subprocess
import time


def ipc(*args):
    """Invoke an `omarchy-shell` IPC command and return stripped stdout."""
    return subprocess.check_output(['omarchy-shell', *args], text=True).strip()


def state():
    """Return the parsed JSON snapshot from `omarchy-shell island state`."""
    return json.loads(ipc('island', 'state'))


def wait_for(check, timeout=5):
    """Poll island state until check(state) is truthy or raise AssertionError on timeout."""
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        value = state()
        if check(value):
            return value
        time.sleep(.1)
    raise AssertionError(state())


def verify_motion(action):
    """Assert fixed Wayland layer geometry and monotonic width during expand or collapse."""
    ipc('island', action)
    end = time.monotonic() + .65
    surfaces = set()
    widths = []
    while time.monotonic() < end:
        snapshot = state()
        widths.append(snapshot['width'])
        layers = json.loads(subprocess.check_output(['hyprctl', 'layers', '-j'], text=True))
        for display in layers.values():
            for level in display['levels'].values():
                for layer in level:
                    if layer['namespace'] == 'dynamic-island':
                        surfaces.add((layer['x'], layer['y'], layer['w'], layer['h']))
        time.sleep(.012)
    assert len(surfaces) == 1, ('Wayland surface resized during motion', surfaces)
    direction = 1 if action == 'expand' else -1
    assert all(direction * (b - a) >= -.01 for a, b in zip(widths, widths[1:])), widths
    current = state()
    expanded_height = current['targetHeight']
    expected = expanded_height if action == 'expand' else state()['compactHeight']
    assert state()['height'] == expected


# Snapshot current DND/style state and run live style, motion, OSD, and notification checks.
original_dnd = ipc('notifications', 'isDnd')
original_style = state()['style']
try:
    # Collapse to compact baseline before testing style switching and expansion motion.
    ipc('island', 'collapse')
    wait_for(lambda s: not s['expanded'] and s['height'] == s['compactHeight'])
    # Verify island/notch style switching, persistence, motion, and invalid style rejection.
    for appearance in ('island', 'notch'):
        assert ipc('island', 'setStyle', appearance) == 'ok'
        wait_for(lambda s: s['style'] == appearance and
                 s['cardY'] == 0)
        time.sleep(.5)
        verify_motion('expand')
        verify_motion('collapse')
        if appearance == 'notch':
            assert state()['topRadius'] == 0
        from pathlib import Path
        saved = json.loads((Path.home() / '.local/state/omarchy/island.json').read_text())
        assert saved['style'] == appearance
    assert ipc('island', 'setStyle', 'unknown') != 'ok'
    assert state()['style'] == 'notch'
    # Verify volume/brightness OSD events display and auto-expire back to compact state.
    for icon in ('volume-high', 'brightness'):
        ipc('osd', 'show', json.dumps({'icon': icon, 'value': '62', 'duration': '1400'}))
        wait_for(lambda s: s['event'] and s['message'] == '62%')
        wait_for(lambda s: not s['event'] and not s['expanded'])
    # Verify DND suppresses notifications and plain text (no HTML interpretation) renders safely.
    ipc('notifications', 'setDnd', 'on')
    subprocess.run(['notify-send', '-a', 'Island verification', 'Island quiet test'], check=True)
    time.sleep(.6)
    assert not state()['event'], 'DND notification appeared in island'
    ipc('notifications', 'setDnd', 'off')
    title = '<img src="https://example.invalid/island-test">'
    subprocess.run(['notify-send', '-a', 'Island verification', title], check=True)
    wait_for(lambda s: s['event'] and s['message'] == title)
    ipc('notifications', 'dismiss', title)
    print('PASS: both styles, saved preference, invalid style rejected, fixed Wayland surface, monotonic expansion/collapse, OSDs, expiry, DND, plain notification text')
finally:
    # Restore original DND mode, dismiss test notifications, collapse, and restore style.
    ipc('notifications', 'setDnd', original_dnd)
    ipc('notifications', 'dismiss', 'Island quiet test')
    ipc('island', 'collapse')
    ipc('island', 'setStyle', original_style)
