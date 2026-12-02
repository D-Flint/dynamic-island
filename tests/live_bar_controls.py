"""Click island header controls and verify native panels stay on its output.

Requires a running desktop, a collapsed enabled island, no pinned island panels,
and no open bar panels. Restores display/appearance, pointer and monitor focus.
"""
import json
from pathlib import Path
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
TARGETS = ('omarchy.clock', 'omarchy.elsewhen', 'omarchy.weather')


def ipc(*args):
    """Run an `omarchy-shell` IPC command and return trimmed stdout."""
    return subprocess.check_output(['omarchy-shell', *args], text=True).strip()


def state():
    """Return the parsed JSON snapshot from `omarchy-shell island state`."""
    return json.loads(ipc('island', 'state'))


def panel_screens():
    """Return output names currently hosting an `omarchy-keyboard-panel` layer."""
    data = json.loads(subprocess.check_output(['hyprctl', 'layers', '-j']))
    return [name for name, display in data.items() for level in display['levels'].values()
            for layer in level if layer['namespace'] == 'omarchy-keyboard-panel']


def focus(name):
    """Move Hyprland monitor focus to the named output."""
    subprocess.run(['hyprctl', 'dispatch', 'hl.dsp.focus({monitor = ' + json.dumps(name) + '})'],
                   check=True, capture_output=True)


def wait_for(predicate, message):
    """Poll `predicate()` up to 6 seconds, raising `message` on timeout."""
    deadline = time.monotonic() + 6
    while time.monotonic() < deadline:
        result = predicate()
        if result:
            return result
        time.sleep(.05)
    raise AssertionError(message)


def main():
    """Exercise hover-open and header control clicks across monitors and appearances."""
    # Verify preconditions and snapshot monitors, focus, cursor, and desktop bounds.
    original = state()
    if panel_screens() or original['expanded'] or original['pinned'] or not original['islandEnabled']:
        raise SystemExit('Requires an enabled, collapsed island and no pinned or open panels')
    monitors = json.loads(subprocess.check_output(['hyprctl', 'monitors', '-j']))
    focused = next(m['name'] for m in monitors if m['focused'])
    cursor = json.loads(subprocess.check_output(['hyprctl', 'cursorpos', '-j']))
    width = max(m['x'] + round((m['height'] if m['transform'] % 2 else m['width']) / m['scale']) for m in monitors)
    height = max(m['y'] + round((m['width'] if m['transform'] % 2 else m['height']) / m['scale']) for m in monitors)
    pointer = None
    results = []
    try:
        with tempfile.TemporaryDirectory(prefix='island-bar-pointer-') as tmp:
            # Generate and compile the Wayland virtual-pointer helper so synthetic
            # hover and left-click events target exact logical coordinates.
            directory = Path(tmp)
            xml = ROOT / 'tests/layout/virtual-pointer.xml'
            subprocess.run(['wayland-scanner', 'client-header', str(xml), str(directory / 'pointer-protocol.h')], check=True)
            subprocess.run(['wayland-scanner', 'private-code', str(xml), str(directory / 'pointer-protocol.c')], check=True)
            subprocess.run(['cc', '-w', '-I' + tmp, str(ROOT / 'tests/layout/pointer.c'), str(directory / 'pointer-protocol.c'), '-lwayland-client', '-o', str(directory / 'pointer')], check=True)
            pointer = subprocess.Popen([str(directory / 'pointer'), str(width), str(height)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)

            def send(command):
                pointer.stdin.write(command + '\n')
                pointer.stdin.flush()
                assert pointer.stdout.readline().strip() == 'ok'

            # Start with the reported failing output when it is connected.
            monitors.sort(key=lambda m: m['name'] != 'HDMI-A-1')
            for monitor in monitors:
                # Move the island to each output and test Clock/Elsewhen/Weather
                # header clicks in both island and notch styles, verifying the
                # resulting panel opens on that output and releases island focus.
                name = monitor['name']
                focus(name)
                assert ipc('island', 'setDisplay', name) == 'ok'
                wait_for(lambda: state()['screenName'] == name, 'Island did not move to ' + name)
                time.sleep(1.2)  # Let the compact placement spring settle after an output change.

                def move(x, y):
                    send(f'm {round(monitor["x"] + x)} {round(monitor["y"] + y)}')

                for style in ('island', 'notch'):
                    ipc('island', 'setStyle', style)
                    for index, target in enumerate(TARGETS):
                        move(20, 300)
                        ipc('island', 'collapse')
                        time.sleep(.3)
                        compact = state()
                        move(compact['clusterX'] + 10, compact['clusterY'] + compact['compactHeight'] / 2)
                        wait_for(lambda: state()['expanded'], 'Hover did not open island')
                        time.sleep(1.6)
                        expanded = state()
                        clock_width = expanded['targetWidth'] - 24 - 144
                        control_x = [12 + clock_width / 2, 12 + clock_width + 8 + 14,
                                     12 + clock_width + 8 + 28 + 8 + 14][index]
                        move(expanded['panelX'] + control_x, expanded['panelY'] + 25)
                        time.sleep(.15)
                        send('b 1')
                        time.sleep(.05)
                        send('b 0')
                        wait_for(panel_screens, target + ' did not open')
                        time.sleep(.6)
                        actual = panel_screens()
                        assert actual == [name], f'{target}: expected {name}, got {actual}'
                        after = state()
                        assert not after['expanded'] and not after['focusGrab'], 'Island retained input/focus'
                        results.append({'islandScreen': name, 'style': style, 'target': target,
                                        'panelScreens': actual, 'hoverExpanded': True, 'focusReleased': True})
                        print('PASS:', name, style, target, flush=True)
                        ipc('shell', 'hide', 'd-flint.island-clock' if target == 'omarchy.clock' else target)
                        wait_for(lambda: not panel_screens(), target + ' did not close')
    finally:
        # Close any open panels on every monitor, restore display/appearance,
        # cursor, monitor focus, and category, and write verification evidence.
        # Shell hide routes to the focused bar; clean each tested output.
        for monitor in monitors:
            focus(monitor['name'])
            for target in TARGETS:
                ipc('shell', 'hide', 'd-flint.island-clock' if target == 'omarchy.clock' else target)
        ipc('island', 'collapse')
        ipc('island', 'setStyle', original['style'])
        ipc('island', 'setDisplay', original['display'])
        if pointer:
            send(f'm {cursor["x"]} {cursor["y"]}')
            pointer.stdin.close()
            pointer.wait(timeout=3)
        focus(focused)
        ipc('island', 'openCategory', original['expandedCategory'])
        ipc('island', 'collapse')
        final = state()
        evidence = {'results': results, 'originalDisplay': original['display'],
                    'finalDisplay': final['display'], 'originalStyle': original['style'],
                    'finalStyle': final['style'], 'finalExpanded': final['expanded'],
                    'playingBefore': original['playing'], 'playingAfter': final['playing']}
        (ROOT / 'review-assets/bar-controls-display-verification.json').write_text(json.dumps(evidence, indent=2) + '\n')


if __name__ == '__main__':
    main()
