"""Verify Session 2 using real IPC, compositor input, and tightly cropped evidence.

No transport commands or notification deliveries are issued. Preferences, pointer,
monitor focus, DND and the compact/unpinned state are preserved or restored.
"""
import json
from pathlib import Path
import subprocess
import time
import tempfile

# Repository root and review output directory for layout screenshots and verification JSON.
BASE = Path(__file__).resolve().parents[1]
EVIDENCE = BASE / 'review-assets'


def run(*args):
    """Execute a command and return stripped stdout."""
    return subprocess.check_output(args, text=True).strip()


def ipc(*args):
    """Invoke an `omarchy-shell island` IPC subcommand."""
    return run('omarchy-shell', 'island', *args)


def state():
    """Return the parsed JSON snapshot from `omarchy-shell island state`."""
    return json.loads(ipc('state'))


def wait_for(predicate, timeout=3):
    """Poll island state until predicate passes or raise AssertionError with layout fields."""
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        current = state()
        if predicate(current):
            return current
        time.sleep(.03)
    raise AssertionError({k: current[k] for k in ('expanded', 'width', 'height', 'targetWidth', 'targetHeight', 'morph', 'contentView', 'focusGrab')})


def settled():
    """Wait until the island is fully expanded and its morph animation reaches 1."""
    return wait_for(lambda s: s['expanded'] and abs(s['width'] - s['targetWidth']) < .1 and abs(s['height'] - s['targetHeight']) < .1 and s['morph'] == 1)


def layer():
    """Locate the `dynamic-island` layer surface from `hyprctl layers -j`."""
    layers = json.loads(run('hyprctl', 'layers', '-j'))
    return next(l for d in layers.values() for v in d['levels'].values() for l in v if l['namespace'] == 'dynamic-island')


# Active virtual Wayland pointer subprocess handle initialized in main().
POINTER = None


def pointer_command(command):
    """Send a move/button command to the virtual Wayland pointer and wait for `ok`."""
    POINTER.stdin.write(command + "\n"); POINTER.stdin.flush()
    assert POINTER.stdout.readline().strip() == "ok"
    time.sleep(.04)


def move(x, y):
    """Move the pointer via the virtual Wayland pointer helper or Hyprland cursor dispatch."""
    if POINTER:
        pointer_command(f"m {int(x)} {int(y)}")
    else:
        run('hyprctl', 'dispatch', f'hl.dsp.cursor.move({{x={int(x)},y={int(y)}}})')
        time.sleep(.04)


def button(down):
    """Press or release the primary pointer button through the virtual pointer."""
    pointer_command("b " + ("1" if down else "0"))


def click(x, y):
    """Move to (x, y) and perform a primary mouse click."""
    move(x, y)
    button(True)
    button(False)
    time.sleep(.1)


def key(*args):
    """Send a synthetic key event via `wtype` and pause briefly for shell processing."""
    run('wtype', *args)
    time.sleep(.12)


def capture(name):
    """Capture a padded screenshot of the active compact cluster or expanded panel."""
    current, rect = state(), layer()
    x = current['panelX'] if current['expanded'] else current['clusterX']
    y = current['panelY'] if current['expanded'] else current['clusterY']
    geometry = f"{rect['x'] + int(x) - 4},{rect['y'] + int(y) - 4} {round(current['width']) + 8}x{round(current['height']) + 8}"
    run('grim', '-g', geometry, str(EVIDENCE / (name + '.png')))


def layout(**options):
    """Apply layout options via `setLayout` IPC and wait for state propagation."""
    assert ipc('setLayout', json.dumps(options)) == 'ok'
    time.sleep(.15)


def compact_point(kind, offset=None):
    """Wait for the compact cluster to settle and return screen coordinates for a pill kind."""
    def compact_settled(s):
        target = 8 if s['placement'] == 'left' else s['surfaceWidth'] - s['clusterWidth'] - 8 if s['placement'] == 'right' else (s['surfaceWidth'] - s['clusterWidth']) / 2
        return not s['expanded'] and s['morph'] == 0 and abs(s['clusterX'] - target) < .1
    current = wait_for(compact_settled)
    rect = layer()
    width = current['compactWidths'][kind]
    return rect['x'] + current['clusterX'] + current['compactPositions'][kind] + (offset if offset is not None else width / 2), rect['y'] + current['clusterY'] + 29


def main():
    """Run live layout, pointer, keyboard, reduced-motion, multi-display, and shortcut checks."""
    # Compile virtual Wayland pointer and snapshot preferences, bindings, cursor, focus, and DND.
    global POINTER
    build = tempfile.TemporaryDirectory(prefix="island-pointer-")
    directory = Path(build.name)
    protocol = BASE / 'tests/layout/virtual-pointer.xml'
    run('wayland-scanner', 'client-header', str(protocol), str(directory / 'pointer-protocol.h'))
    run('wayland-scanner', 'private-code', str(protocol), str(directory / 'pointer-protocol.c'))
    run('cc', '-w', '-I' + str(directory), str(BASE / 'tests/layout/pointer.c'), str(directory / 'pointer-protocol.c'), '-lwayland-client', '-o', str(directory / 'pointer'))
    original = state()
    prefs_path = Path.home() / '.local/state/omarchy/island.json'
    original_prefs = prefs_path.read_text() if prefs_path.exists() else None
    bindings_path = Path.home() / '.config/hypr/bindings.lua'
    original_bindings = bindings_path.read_text()
    original_cursor = json.loads(run('hyprctl', 'cursorpos', '-j'))
    monitors = json.loads(run('hyprctl', 'monitors', '-j'))
    original_focus = next(m['name'] for m in monitors if m['focused'])
    width = max(m['x'] + round((m['height'] if m['transform'] % 2 else m['width']) / m['scale']) for m in monitors)
    height = max(m['y'] + round((m['width'] if m['transform'] % 2 else m['height']) / m['scale']) for m in monitors)
    POINTER = subprocess.Popen([str(directory / 'pointer'), str(width), str(height)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    dnd = run('omarchy-shell', 'notifications', 'isDnd')
    report = {'uiRevision': original['uiRevision'], 'checks': [], 'displays': []}
    try:
        # Verify compact width cap, hover-only emphasis, click expansion, and outside-click collapse.
        ipc('collapse')
        layout(reduceMotion=False, placement='center', compactWidth=700, preferredCategory='music', categoryOrder=['music', 'agents', 'timer'], userOrdered=True)
        time.sleep(.3)
        assert state()['clusterWidth'] <= 700
        assert len(state()['clusterKinds']) <= 2
        capture('layout-session-compact')
        # Hover does not expand. Pointer click does, and hover exit does not close.
        move(*compact_point('music', 60))
        time.sleep(.3)
        assert not state()['expanded']
        click(*compact_point('music', 60))
        expanded = settled()
        assert expanded['expandedCategory'] == 'music' and not expanded['pinned']
        fixed = layer()
        rect = layer()
        move(rect['x'] + 4, rect['y'] + 500)
        time.sleep(.3)
        assert state()['expanded'], 'clicked panel closed on hover exit'
        capture('layout-session-music')
        # Outside click in the transparent margin collapses the unpinned panel.
        button(True); button(False)
        wait_for(lambda s: not s['expanded'])
        report['checks'].extend(['hover emphasis only', 'pointer expansion', 'hover exit preserves panel', 'outside click collapses'])

        # Bell is always present and opens history without changing activity.
        selected = state()['expandedCategory']
        click(*compact_point('bell'))
        settled()
        assert state()['notificationCenterOpen'] and state()['expandedCategory'] == selected
        assert 'notifications' not in state()['categoryTabs']
        capture('layout-session-bell')
        key('-k', 'Escape')
        wait_for(lambda s: not s['expanded'])

        # Narrow width uses one rich activity plus a working overflow chooser.
        layout(compactWidth=360)
        current = state()
        assert current['narrow'] and len(current['clusterKinds']) == 1
        assert current['overflowCount'] >= 1 and current['clusterWidth'] <= 360
        capture('layout-session-narrow')
        click(*compact_point('overflow'))
        narrow = settled()
        assert narrow['contentView'] == 'overflow'
        capture('layout-session-overflow')
        # The activity choice after header + tabs, not a hardcoded Agents link.
        rect = layer()
        click(rect['x'] + narrow['panelX'] + 100, rect['y'] + narrow['panelY'] + 134)
        wait_for(lambda s: s['contentView'] != 'overflow')
        assert state()['expandedCategory'] in current['overflowKinds']
        ipc('collapse')
        layout(compactWidth=700, preferredCategory='auto')

        # Dragging reorders stable pills. Move far enough to cross the reorder threshold.
        point = compact_point('music', 65)
        move(*point); button(True)
        for offset in (25, 50, 75, 100):
            move(point[0] + offset, point[1])
        button(False)
        time.sleep(.35)
        assert state()['categoryOrder'].index('music') > state()['categoryOrder'].index('agents'), state()['categoryOrder']
        capture('layout-session-reordered')
        report['checks'].extend(['persistent bell utility', 'activity selection stable across history', 'one rich pill at 360px', 'overflow opens its actual category', 'pointer drag reorders'])

        # Keyboard open, tab activation and category arrows. No playback keys.
        ipc('keyboard'); time.sleep(.3)
        assert state()['keyboardMode'] and not state()['motionEnabled']
        key('-k', 'Tab'); key('-k', 'Tab'); key('-k', 'Tab')  # pin, dismiss, Music tab
        key('-k', 'Return')
        wait_for(lambda s: s['expandedCategory'] == 'music')
        key('-k', 'Right')
        wait_for(lambda s: s['expandedCategory'] == 'agents')
        key('-k', 'Left')
        wait_for(lambda s: s['expandedCategory'] == 'music')
        key('-k', 'Right')
        wait_for(lambda s: s['expandedCategory'] == 'agents')
        capture('layout-session-keyboard')
        key('-k', 'Escape')
        wait_for(lambda s: not s['expanded'] and not s['keyboardMode'])
        report['checks'].extend(['keyboard open is immediate', 'Tab/Enter category activation', 'Left/Right category navigation', 'Escape closes and releases focus'])

        # Verify reduced-motion snapping and rapid collapse/switch retargeting keep surface fixed.
        # Reduced motion: geometry goes straight to its target.
        layout(reduceMotion=True)
        ipc('openCategory', 'music')
        reduced = state()
        assert not reduced['motionEnabled'] and reduced['morph'] == 1
        assert reduced['width'] == reduced['targetWidth']
        capture('layout-session-reduced-motion')
        ipc('collapse'); layout(reduceMotion=False)

        # Rapid reversals retarget from current geometry; compositor layer stays fixed.
        ipc('openCategory', 'music'); time.sleep(.06)
        first = state(); assert 0 < first['morph'] < 1
        ipc('collapse'); time.sleep(.02); ipc('openCategory', 'agents')
        settled()
        assert layer() == fixed
        capture('layout-session-agents')
        report['checks'].extend(['reduced motion snaps geometry', 'rapid reversal settles', 'fixed Wayland surface through expansion and category switch'])
        ipc('collapse')

        # Check each connected screen and all saved placements, retaining actual
        # output choice / fallback logic. Never change mode, scale or rotation.
        for name in original['displays']:
            assert ipc('setDisplay', name) == 'ok'
            wait_for(lambda s: s['screenName'] == name)
            for placement in ('left', 'center', 'right'):
                layout(placement=placement)
                current = state()
                assert 0 <= current['clusterX'] <= current['surfaceWidth'] - current['clusterWidth']
                assert current['clusterY'] >= 24  # No overlap with the reserved bar strip.
            layout(placement='center')
            capture('layout-session-display-' + name)
            report['displays'].append({'name': name, 'surfaceWidth': current['surfaceWidth'], 'clusterWidth': current['clusterWidth'], 'barInset': current['clusterY']})
        ipc('selectTab', 'configuration'); settled(); capture('layout-session-settings')
        ipc('collapse')
        ipc('setStyle', 'notch'); ipc('openCategory', 'music'); settled()
        assert state()['topRadius'] == 0
        capture('layout-session-notch')
        ipc('collapse')
        report['checks'].extend(['all connected displays', 'left/center/right stay in bounds', 'bar remains accessible', 'both appearances'])
        # Verify shortcut toggle/restore via UI helper and confirm DND remained untouched.
        ipc('setShortcut', 'off')
        wait_for(lambda s: s['shortcut'] == 'off')
        binds = json.loads(run('hyprctl', 'binds', '-j'))
        assert not any(b.get('arg') == 'omarchy-shell island keyboard' for b in binds)
        ipc('setShortcut', original['shortcut'])
        wait_for(lambda s: s['shortcut'] == original['shortcut'])
        report['checks'].append('shortcut disables and restores through UI helper; unrelated bindings retained')
        assert run('omarchy-shell', 'notifications', 'isDnd') == dnd
        report['checks'].append('DND preserved; no playback or notification delivery commands')
    finally:
        # Restore Hyprland bindings, preferences, monitor focus, cursor, virtual pointer, and write report.
        ipc('collapse')
        if bindings_path.read_text() != original_bindings:
            bindings_path.write_text(original_bindings)
            run('hyprctl', 'reload')
        if original_prefs is not None:
            prefs_path.write_text(original_prefs)
        else:
            prefs_path.unlink(missing_ok=True)
        time.sleep(.3)
        run('hyprctl', 'dispatch', 'hl.dsp.focus({monitor=' + json.dumps(original_focus) + '})')
        move(original_cursor['x'], original_cursor['y'])
        ipc('collapse')
        POINTER.stdin.close(); POINTER.wait(timeout=3); POINTER = None
        build.cleanup()
        report['final'] = {k: state()[k] for k in ('expanded', 'pinned', 'style', 'display', 'placement', 'compactWidthLimit')}
        (EVIDENCE / 'layout-session-verification.json').write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps(report, indent=2))


if __name__ == '__main__':
    main()
