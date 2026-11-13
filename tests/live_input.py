"""Verify hover and click-through using a disposable window below the island."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time

from live_bar_controls import ROOT, focus, ipc, panel_screens, state, wait_for

PROBE = '''import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
ShellRoot {
  id: root
  property int clicks: 0
  PanelWindow {
    id: window
    screen: Quickshell.screens.find(s => s.name === Quickshell.env("ISLAND_PROBE_SCREEN"))
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "island-input-probe"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    MouseArea { anchors.fill: parent; onClicked: root.clicks++ }
  }
  IpcHandler {
    target: "probe"
    function count(): int { return root.clicks }
  }
}
'''


def main():
    original = state()
    if original['expanded'] or original['pinned'] or not original['islandEnabled'] or panel_screens():
        raise SystemExit('Requires an enabled collapsed island, with no pinned or open panels')
    monitors = json.loads(subprocess.check_output(['hyprctl', 'monitors', '-j']))
    monitor = next(m for m in monitors if m['name'] == original['screenName'])
    focused = next(m['name'] for m in monitors if m['focused'])
    cursor = json.loads(subprocess.check_output(['hyprctl', 'cursorpos', '-j']))
    width = max(m['x'] + round((m['height'] if m['transform'] % 2 else m['width']) / m['scale']) for m in monitors)
    height = max(m['y'] + round((m['width'] if m['transform'] % 2 else m['height']) / m['scale']) for m in monitors)
    pointer = probe = None
    report = []
    try:
        with tempfile.TemporaryDirectory(prefix='island-input-') as tmp:
            directory = Path(tmp)
            config = directory / 'shell.qml'
            config.write_text(PROBE)
            subprocess.run(['wayland-scanner', 'client-header', str(ROOT / 'tests/layout/virtual-pointer.xml'), str(directory / 'pointer-protocol.h')], check=True)
            subprocess.run(['wayland-scanner', 'private-code', str(ROOT / 'tests/layout/virtual-pointer.xml'), str(directory / 'pointer-protocol.c')], check=True)
            subprocess.run(['cc', '-w', '-I' + tmp, str(ROOT / 'tests/layout/pointer.c'), str(directory / 'pointer-protocol.c'), '-lwayland-client', '-o', str(directory / 'pointer')], check=True)
            with (directory / 'probe.log').open('w') as log:
                probe = subprocess.Popen(['quickshell', '-p', str(config), '--no-color'], env=dict(os.environ, ISLAND_PROBE_SCREEN=monitor['name']), stdout=log, stderr=subprocess.STDOUT)
                pointer = subprocess.Popen([str(directory / 'pointer'), str(width), str(height)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)

                def count():
                    result = subprocess.run(['quickshell', 'ipc', '-p', str(config), 'call', 'probe', 'count'], capture_output=True, text=True)
                    return int(result.stdout.strip()) if result.returncode == 0 else -1

                wait_for(lambda: count() >= 0, 'Probe did not start: ' + (directory / 'probe.log').read_text())

                def send(command):
                    pointer.stdin.write(command + '\n')
                    pointer.stdin.flush()
                    assert pointer.stdout.readline().strip() == 'ok'

                def move(x, y):
                    send(f'm {round(monitor["x"] + x)} {round(monitor["y"] + y)}')
                    time.sleep(.15)

                def click_through(x, y):
                    before = count()
                    move(x, y)
                    send('b 1')
                    time.sleep(.05)
                    send('b 0')
                    wait_for(lambda: count() == before + 1, 'Transparent island area blocked the underlying click')

                for style in ('island', 'notch'):
                    ipc('island', 'setStyle', style)
                    move(20, 300)
                    ipc('island', 'collapse')
                    time.sleep(.8)
                    compact = state()
                    # One point beside the pill in the bar; one in the full-screen clear area.
                    click_through(20, compact['compactHeight'] / 2)
                    click_through(20, 200)
                    move(compact['clusterX'] + 10, compact['clusterY'] + compact['compactHeight'] / 2)
                    wait_for(lambda: state()['expanded'], 'Actual pointer hover did not expand island')
                    expanded = state()
                    assert not expanded['panelOpen'] and not expanded['focusGrab'], 'Hover stole keyboard focus'
                    move(20, 300)
                    wait_for(lambda: not state()['expanded'] and state()['morph'] == 0, 'Hover exit did not collapse island')
                    click_through(20, 200)
                    report.append({'style': style, 'screen': monitor['name'], 'hoverExpanded': True,
                                   'hoverCollapsed': True, 'hoverKeptKeyboardFocus': True,
                                   'transparentClicksReceivedBelow': 3})
                    print('PASS:', style, 'hover, exit and three click-through checks', flush=True)
    finally:
        if probe:
            probe.terminate()
            probe.wait(timeout=5)
        if pointer:
            send(f'm {cursor["x"]} {cursor["y"]}')
            pointer.stdin.close()
            pointer.wait(timeout=3)
        focus(focused)
        ipc('island', 'setStyle', original['style'])
        ipc('island', 'collapse')
        final = state()
        evidence = {'results': report, 'finalExpanded': final['expanded'],
                    'styleRestored': final['style'] == original['style'],
                    'playingBefore': original['playing'], 'playingAfter': final['playing']}
        (ROOT / 'review-assets/island-input-verification.json').write_text(json.dumps(evidence, indent=2) + '\n')


if __name__ == '__main__':
    main()
