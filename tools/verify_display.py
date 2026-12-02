"""Verify installed display selection; restore focus and the saved preference."""
import json
from pathlib import Path
import subprocess
import time


def ipc(*args):
    """Invoke an `omarchy-shell island` IPC subcommand and return stripped stdout."""
    return subprocess.check_output(['omarchy-shell', 'island', *args], text=True).strip()


def state():
    """Return the parsed JSON snapshot from `omarchy-shell island state`."""
    return json.loads(ipc('state'))


def wait_for(predicate):
    """Poll island state until predicate returns truthy or raise AssertionError on timeout."""
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        current = state()
        if predicate(current):
            return current
        time.sleep(.1)
    raise AssertionError(current)


def focus(name):
    """Focus the named Hyprland monitor using `hl.dsp.focus`."""
    expression = 'hl.dsp.focus({monitor = ' + json.dumps(name) + '})'
    subprocess.run(['hyprctl', 'dispatch', expression], check=True, capture_output=True)


def capture(name):
    """Assert single-layer monitor match and capture a cropped screenshot into review-assets."""
    current = state()
    layers = json.loads(subprocess.check_output(['hyprctl', 'layers', '-j'], text=True))
    matches = [(monitor, layer) for monitor, display in layers.items()
               for level in display['levels'].values() for layer in level
               if layer['namespace'] == 'dynamic-island']
    assert len(matches) == 1, matches
    monitor, layer = matches[0]
    assert monitor == current['screenName'], (monitor, current['screenName'])
    geometry = f"{layer['x']},{layer['y']} {layer['w']}x{int(current['height'] + 5)}"
    subprocess.run(['grim', '-g', geometry, str(Path('review-assets') / f'{name}.png')], check=True)


# Snapshot initial island state, focused monitor, and saved preferences before running checks.
original = state()
monitors = json.loads(subprocess.check_output(['hyprctl', '-j', 'monitors'], text=True))
original_focus = next(monitor['name'] for monitor in monitors if monitor['focused'])
preferences_path = Path.home() / '.local/state/omarchy/island.json'
original_preferences = preferences_path.read_text() if preferences_path.exists() else None
try:
    # Verify tab selection, invalid-tab rejection, and OSD expiry pause on the configuration tab.
    ipc('collapse')
    assert state()['activeTab'] == 'activity'
    assert ipc('selectTab', 'invalid') == 'invalid tab'
    assert state()['activeTab'] == 'activity'
    subprocess.run(['omarchy-shell', 'osd', 'show', json.dumps({
        'message': 'Configuration tab verification', 'duration': '1400'
    })], check=True, capture_output=True)
    ipc('selectTab', 'configuration')
    wait_for(lambda s: s['event'] and not s['eventTimerRunning'])
    time.sleep(1.5)
    assert state()['event'] and state()['activeTab'] == 'configuration'
    ipc('selectTab', 'activity')
    wait_for(lambda s: not s['event'])
    ipc('collapse')
    # Verify follow vs fixed monitor tracking, invalid display rejection, and persisted style/display prefs.
    assert ipc('setDisplay', 'follow') == 'ok'
    for name in original['displays']:
        focus(name)
        wait_for(lambda s: s['screenName'] == name)
    fixed = original['displays'][0]
    assert ipc('setDisplay', fixed) == 'ok'
    for name in original['displays']:
        focus(name)
        time.sleep(.2)
        assert state()['screenName'] == fixed
    assert ipc('setDisplay', 'not-a-connected-display') != 'ok'
    assert state()['display'] == fixed
    assert ipc('setStyle', 'notch') == 'ok'
    time.sleep(.2)
    saved = json.loads(preferences_path.read_text())
    assert saved['display'] == fixed and saved['style'] == 'notch'
    assert ipc('setStyle', original['style']) == 'ok'
    # Navigate the tab strip and both settings groups using real keyboard input and Escape/Return dismissal.
    focus(fixed)
    ipc('keyboard')
    wait_for(lambda s: s['keyboardMode'] and s['height'] == s['targetHeight'])
    time.sleep(.3)  # Let the compositor grant the exclusive keyboard focus.
    subprocess.run(['wtype', '-k', 'Tab', '-k', 'Tab', '-k', 'Right'], check=True)
    wait_for(lambda s: s['activeTab'] == 'configuration' and s['height'] == s['targetHeight'])
    subprocess.run(['wtype', '-k', 'Left'], check=True)
    wait_for(lambda s: s['activeTab'] == 'activity')
    subprocess.run(['wtype', '-k', 'Right'], check=True)
    wait_for(lambda s: s['activeTab'] == 'configuration')
    subprocess.run(['wtype', '-k', 'Tab', '-k', 'Return'], check=True)
    wait_for(lambda s: s['style'] == 'island' and s['activeTab'] == 'configuration')
    subprocess.run(['wtype', '-k', 'Tab', '-k', 'space'], check=True)
    wait_for(lambda s: s['style'] == 'notch' and s['activeTab'] == 'configuration')
    time.sleep(.3)
    capture('configuration-tab-keyboard')
    subprocess.run(['wtype', '-k', 'Tab', '-k', 'Return'], check=True)
    wait_for(lambda s: s['display'] == 'follow' and not s['displayChooserOpen'])
    assert not state()['keyboardMode']
    assert state()['activeTab'] == 'activity'
    # Confirm a loaded preference can retain an absent monitor and use focus.
    saved = json.loads(preferences_path.read_text())
    preferences_path.write_text(json.dumps(dict(saved, display='disconnected-test')) + '\n')
    wait_for(lambda s: s['displayMissing'] and s['screenName'] == fixed)
    assert ipc('setDisplay', 'follow') == 'ok'
    # Capture expanded activity/configuration views and verify selector fits within surfaceHeight.
    ipc('expand')
    time.sleep(.4)
    capture('activity-tab')
    ipc('toggleDisplays')
    time.sleep(.4)
    capture('configuration-tab')
    assert state()['height'] <= state()['surfaceHeight']
    print('PASS: tabs, invalid tab, paused event expiry, keyboard tab/appearance/display selection, close resets tab, focus on every monitor, fixed monitor, invalid choice, persisted style/display, disconnected preference fallback, selector geometry')
finally:
    # Collapse island and restore original preferences, style, display mode, and monitor focus.
    ipc('collapse')
    if original_preferences is not None:
        preferences_path.write_text(original_preferences)
        wait_for(lambda s: s['display'] == original['display'] and s['style'] == original['style'])
    else:
        ipc('setStyle', original['style'])
        ipc('setDisplay', original['display'])
    focus(original_focus)
