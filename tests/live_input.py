"""Verify hover and click-through using a disposable window below the island."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time

from live_bar_controls import ROOT, focus, ipc, panel_screens, state, wait_for

# Disposable Quickshell layer placed underneath the island to count click-throughs.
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
    """Run Wayland hover, click-through, header nav, and relocation checks."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--report', type=Path, default=ROOT / 'review-assets/island-input-verification.json')
    args = parser.parse_args()
    # Snapshot initial island state and require an idle unpinned collapsed baseline.
    original = state()
    if original['expanded'] or original['pinned'] or not original['islandEnabled'] or panel_screens():
        raise SystemExit('Requires an enabled collapsed island, with no pinned or open panels')
    monitors = json.loads(subprocess.check_output(['hyprctl', 'monitors', '-j']))
    monitor = next(m for m in monitors if m['name'] == original['screenName'])
    focused = next(m['name'] for m in monitors if m['focused'])
    cursor = json.loads(subprocess.check_output(['hyprctl', 'cursorpos', '-j']))
    # Hyprland scales virtual-pointer coordinates across the active layout's
    # bounding box. Its top-left can differ from global zero after hotplug.
    left = min(m['x'] for m in monitors)
    top = min(m['y'] for m in monitors)
    width = max(m['x'] + round((m['height'] if m['transform'] % 2 else m['width']) / m['scale']) for m in monitors) - left
    height = max(m['y'] + round((m['width'] if m['transform'] % 2 else m['height']) / m['scale']) for m in monitors) - top
    pointer = probe = None
    report = []
    explicit_open = output_relocation = display_changed = False
    try:
        # Compile the Wayland virtual pointer and launch both pointer and QML probe.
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
                    """Query the click counter from the disposable QML probe over IPC."""
                    result = subprocess.run(['quickshell', 'ipc', '-p', str(config), 'call', 'probe', 'count'], capture_output=True, text=True)
                    return int(result.stdout.strip()) if result.returncode == 0 else -1

                def send(command):
                    """Send one virtual-pointer command and wait for its ok reply."""
                    pointer.stdin.write(command + '\n')
                    pointer.stdin.flush()
                    assert pointer.stdout.readline().strip() == 'ok'

                def move_global(x, y):
                    """Move the virtual pointer using global layout-offset coordinates."""
                    send(f'm {round(x - left)} {round(y - top)}')

                wait_for(lambda: count() >= 0, 'Probe did not start: ' + (directory / 'probe.log').read_text())

                def move(x, y):
                    """Move the pointer to monitor-local (x, y) and allow hover state to settle."""
                    move_global(monitor['x'] + x, monitor['y'] + y)
                    time.sleep(.15)

                def hover_pill():
                    """Move the pointer onto the compact pill center."""
                    # Aim inside the pill even while its compact width is changing.
                    compact = state()
                    move(compact['clusterX'] + compact['width'] / 2,
                         compact['clusterY'] + compact['compactHeight'] / 2)

                def click_through(x, y):
                    """Click at (x, y) and assert the underlying probe window receives it."""
                    before = count()
                    move(x, y)
                    send('b 1')
                    time.sleep(.05)
                    send('b 0')
                    wait_for(lambda: count() == before + 1, 'Transparent island area blocked the underlying click')

                # Exercise click-through, hover expansion, and header nav in both styles.
                for style in ('island', 'notch'):
                    ipc('island', 'setStyle', style)
                    move(20, 300)
                    ipc('island', 'collapse')
                    time.sleep(.8)
                    compact = state()
                    # One point beside the pill in the bar; one in the full-screen clear area.
                    click_through(20, compact['compactHeight'] / 2)
                    click_through(20, 200)
                    hover_pill()
                    wait_for(lambda: state()['expanded'], 'Actual pointer hover did not expand island')
                    expanded = state()
                    assert not expanded['panelOpen'] and not expanded['focusGrab'], 'Hover stole keyboard focus'
                    move(20, 300)
                    wait_for(lambda: not state()['expanded'] and state()['morph'] == 0, 'Hover exit did not collapse island')
                    click_through(20, 200)

                    # Using the preview's tabs and header must preserve hover dismissal.
                    for target in ('audio', 'hardware', 'displays', 'configuration', 'notifications'):
                        hover_pill()
                        expanded = wait_for(lambda: (s := state())['expanded'] and
                                            (not s['motionEnabled'] or s['morph'] == 1) and s,
                                            'Hover preview did not settle for ' + target)
                        point = expanded['headerTargets'][target]
                        move(expanded['panelX'] + point['x'], expanded['panelY'] + point['y'])
                        send('b 1')
                        send('b 0')
                        wait_for(lambda: state()['contentView'] == target, 'Header did not open ' + target)
                        time.sleep(.35)
                        inside = state()
                        assert inside['expanded'], 'Preview closed while the pointer was still inside ' + target
                        assert inside['panelOpen'], 'Header navigation did not enable keyboard focus for ' + target
                        move(20, 300)
                        wait_for(lambda: not state()['expanded'] and state()['morph'] == 0,
                                 'Leaving a hover preview after opening ' + target + ' did not collapse it')

                    report.append({'style': style, 'screen': monitor['name'], 'hoverExpanded': True,
                                   'hoverCollapsed': True, 'hoverKeptKeyboardFocus': True,
                                   'headerNavigationCollapsed': True,
                                   'transparentClicksReceivedBelow': 3})
                    print('PASS:', style, 'hover, header navigation, exit and three click-through checks', flush=True)

                # The explicit open path still allows the pointer to leave.
                ipc('island', 'openCategory', 'audio')
                wait_for(lambda: state()['panelOpen'], 'Explicit Audio open did not acquire the hub')
                move(30, 320)
                time.sleep(.4)
                assert state()['expanded'], 'Explicit Audio open collapsed on pointer exit'
                explicit_open = True
                ipc('island', 'collapse')

                # Follow-focus relocation can arrive before the hover-exit timer fires.
                other = next((m for m in monitors if m['name'] != monitor['name']), None)
                if other:
                    if original['display'] != 'follow':
                        focus(monitor['name'])
                        assert ipc('island', 'setDisplay', 'follow') == 'ok'
                        display_changed = True
                        wait_for(lambda: state()['screenName'] == monitor['name'], 'Follow-focus display did not settle')
                    wait_for(lambda: state()['morph'] == 0, 'Explicit hub did not finish collapsing')
                    hover_pill()
                    wait_for(lambda: state()['expanded'], 'Hover did not open before output switch')
                    move_global(other['x'] + 20, other['y'] + 300)
                    focus(other['name'])
                    wait_for(lambda: (s := state())['screenName'] == other['name'] and not s['expanded'],
                             'Leaving a hover preview during output relocation did not collapse it')
                    output_relocation = True
                    print('PASS: hover exit during output relocation', flush=True)
    finally:
        # Stop probe/pointer, restore cursor, focus, display, style, and write report.
        if probe:
            probe.terminate()
            probe.wait(timeout=5)
        if pointer:
            move_global(cursor['x'], cursor['y'])
            pointer.stdin.close()
            pointer.wait(timeout=3)
        focus(focused)
        if display_changed:
            assert ipc('island', 'setDisplay', original['display']) == 'ok'
        ipc('island', 'setStyle', original['style'])
        ipc('island', 'collapse')
        final = state()
        evidence = {'results': report, 'finalExpanded': final['expanded'],
                    'explicitOpenSurvivedExit': explicit_open, 'hoverClosedOnOutputRelocation': output_relocation,
                    'displayRestored': final['display'] == original['display'],
                    'styleRestored': final['style'] == original['style'],
                    'playingBefore': original['playing'], 'playingAfter': final['playing']}
        args.report.write_text(json.dumps(evidence, indent=2) + '\n')


if __name__ == '__main__':
    main()
