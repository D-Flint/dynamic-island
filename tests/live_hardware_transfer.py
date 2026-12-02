"""Verify fan point editing and transfer with real input and no ASUS writes."""
import json
import math
from pathlib import Path
import subprocess
import sys
import tempfile
import time

from live_bar_controls import ROOT, focus, ipc, state, wait_for

sys.path.insert(0, str(ROOT / "src/hardware"))
import Hardware


def main():
    """Verify fan curve UI edits, clipboard/preset transfers, and zero ASUS writes."""
    # Snapshot island, ASUS hardware, monitor bounding box, preset file, and clipboard.
    original = state()
    before = Hardware.status()
    monitors = json.loads(subprocess.check_output(['hyprctl', 'monitors', '-j']))
    monitor = next(m for m in monitors if m['name'] == original['screenName'])
    cursor = json.loads(subprocess.check_output(['hyprctl', 'cursorpos', '-j']))
    focused = next(m['name'] for m in monitors if m['focused'])
    width = max(m['x'] + round((m['height'] if m['transform'] % 2 else m['width']) / m['scale']) for m in monitors)
    height = max(m['y'] + round((m['width'] if m['transform'] % 2 else m['height']) / m['scale']) for m in monitors)
    min_x = min(m['x'] for m in monitors)
    min_y = min(m['y'] for m in monitors)
    width -= min_x
    height -= min_y
    profile = before['activeProfile']
    preset = Path.home() / '.local/state/omarchy/island-hardware/curves' / f'{profile}-CPU.json'
    import os
    if os.environ.get('XDG_STATE_HOME'):
        preset = Path(os.environ['XDG_STATE_HOME']) / 'omarchy/island-hardware/curves' / f'{profile}-CPU.json'
    saved_preset = preset.read_bytes() if preset.exists() else None
    types = subprocess.run(['wl-paste', '--list-types'], capture_output=True, text=True)
    mime = types.stdout.splitlines()[0] if types.returncode == 0 and types.stdout.splitlines() else None
    clipboard = subprocess.check_output(['wl-paste', '--no-newline', '--type', mime]) if mime else None
    pointer = None
    results = {}
    try:
        # Build and spawn the scroll-capable Wayland virtual pointer helper.
        with tempfile.TemporaryDirectory(prefix='island-hardware-pointer-') as tmp:
            directory = Path(tmp)
            xml = ROOT / 'tests/layout/virtual-pointer.xml'
            subprocess.run(['wayland-scanner', 'client-header', str(xml), str(directory / 'pointer-protocol.h')], check=True)
            subprocess.run(['wayland-scanner', 'private-code', str(xml), str(directory / 'pointer-protocol.c')], check=True)
            source = (ROOT / 'tests/layout/pointer.c').read_text().replace('unsigned x, y, state;', 'unsigned x, y, state; int scroll;')
            source = source.replace('else if (sscanf(line, "b %u", &state) == 1)', 'else if (sscanf(line, "s %d", &scroll) == 1)\n      zwlr_virtual_pointer_v1_axis(pointer, now(), WL_POINTER_AXIS_VERTICAL_SCROLL, wl_fixed_from_int(scroll));\n    else if (sscanf(line, "b %u", &state) == 1)')
            (directory / 'pointer.c').write_text(source)
            subprocess.run(['cc', '-w', '-I' + tmp, str(directory / 'pointer.c'), str(directory / 'pointer-protocol.c'), '-lwayland-client', '-o', str(directory / 'pointer')], check=True)
            pointer = subprocess.Popen([str(directory / 'pointer'), str(width), str(height)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)

            def send(command):
                """Send one pointer command (adjusting moves by min_x/min_y) and await ok."""
                if command.startswith('m '):
                    _, x, y = command.split()
                    command = f'm {int(x) - min_x} {int(y) - min_y}'
                pointer.stdin.write(command + '\n'); pointer.stdin.flush()
                assert pointer.stdout.readline().strip() == 'ok'

            def hw():
                """Return the current hardware sub-object from island IPC state."""
                return state()['hardware']

            def ready():
                """Report whether the hardware bridge is loaded and idle."""
                return hw()['ready'] and not hw()['busy']

            def reveal(name):
                """Scroll until target control is inside the panel viewport and return it."""
                wait_for(ready, 'Hardware bridge busy')
                time.sleep(.5)
                for attempt in range(15):
                    s = state()
                    target = s['hardware']['targets'][name]
                    if 0 <= target['y'] < s['height'] - 12:
                        break
                    send(f'm {monitor["x"] + round(s["panelX"] + 200)} {monitor["y"] + round(min(s["height"] - 30, 500))}')
                    send('s ' + ('100' if target['y'] >= s['height'] - 12 else '-100'))
                    time.sleep(.6)
                else:
                    raise AssertionError('Could not reveal ' + name)
                assert target['enabled'], name + ' disabled'
                return s, target

            def move(x, y):
                """Move the virtual pointer to monitor-local coordinates (x, y)."""
                send(f'm {monitor["x"] + round(x)} {monitor["y"] + round(y)}')

            def click(name):
                """Reveal, hover-settle, re-resolve, and click the named control."""
                s, target = reveal(name)
                print('CLICK', name, target, 'panel', s['panelX'], s['panelY'], s['height'], 'expanded', s['expanded'], flush=True)
                move(target['x'], target['y'])
                time.sleep(.25)
                # Scrolling and the spring can still change a control's
                # position after entering it. Resolve its center again.
                target = state()['hardware']['targets'][name]
                move(target['x'], target['y'])
                send('b 1'); time.sleep(.05); send('b 0'); time.sleep(.15)

            def field(name, value):
                """Focus a numeric field, replace its text via wtype, and Tab out."""
                click(name + '.input')
                subprocess.run(['wtype', '-M', 'ctrl', '-k', 'a', '-m', 'ctrl', str(value), '-k', 'Tab'], check=True)
                time.sleep(.15)

            def capture(name):
                """Capture a grim screenshot of the expanded island panel into review-assets."""
                time.sleep(.4)
                s = state()
                geometry = f'{monitor["x"] + math.floor(s["panelX"])},{monitor["y"] + math.floor(s["panelY"])} {math.ceil(s["targetWidth"])}x{math.ceil(s["height"])}'
                subprocess.run(['grim', '-g', geometry, str(ROOT / 'review-assets' / name)], check=True)

            # Phase 1: open CPU curve, verify clean point pick, Copy, and Save preset.
            ipc('island', 'openCategory', 'hardware')
            wait_for(ready, 'Hardware did not load')
            time.sleep(1.5)
            click('hardware.fans')
            click('hardware.profile.' + profile)
            click('hardware.fan.CPU')
            original_curve = {'points': hw()['points'], 'enabled': before['profiles'][profile]['CPU']['enabled']}
            click('hardware.point.1')
            assert hw()['points'] == original_curve['points'] and not hw()['curveDirty'], 'Picking a point edited the clean curve'
            results['pointPickKeepsCleanCurveAndRawDuty'] = True
            click('hardware.copy')
            wait_for(lambda: ready() and hw()['receipt'] == 'Fan curve copied.', 'Copy failed')
            copied = subprocess.check_output(['wl-paste', '--no-newline'], text=True)
            document = json.loads(copied)
            assert document['points'] == original_curve['points']
            results['clipboardPreservesExactValues'] = True
            click('hardware.save')
            wait_for(lambda: ready() and hw()['receipt'].startswith('Preset saved:'), 'Save failed')
            assert json.loads(preset.read_text()) == document
            # Use a known draft so factory curves with coincident handles or
            # flat segments cannot make the movement assertions ambiguous.
            # Phase 2: paste a synthetic 8-point fixture, verify all 8 point selections,
            # and verify held pointer dragging clamps coordinates against neighbors.
            points = [{'temp': 25 + 10 * i, 'pwm': 24 + 28 * i} for i in range(8)]
            subprocess.run(['wl-copy', '--', json.dumps(dict(document, points=points))], check=True)
            click('hardware.paste')
            wait_for(lambda: ready() and hw()['points'] == points, 'Fixture paste failed')
            for index in range(8):
                click(f'hardware.point.{index}')
                current = hw()
                assert current['selectedPoint'] == index
                assert f'hardware.temp.{index}.input' in current['targets']
                assert f'hardware.duty.{index}.input' in current['targets']
                assert current['points'] == points, 'Point selection changed stored coordinates'
            results['allEightPointSelections'] = True

            # A held drag updates the selected point and clamps to its next
            # neighbor in both directions, without changing any other point.
            reveal('hardware.point.3')
            targets = hw()['targets']
            start = targets['hardware.point.3']
            neighbor = targets['hardware.point.4']
            move(start['x'], start['y'])
            time.sleep(.2)
            send('b 1')
            try:
                move(neighbor['x'] + 12, neighbor['y'] - 12)
                clamped = list(points)
                clamped[3] = points[4]
                wait_for(lambda: hw()['points'] == clamped, 'Drag did not clamp both coordinates while held')
                assert hw()['selectedPoint'] == 3
                assert Hardware.status()['profiles'] == before['profiles'], 'Drag wrote a hardware curve'
                move(start['x'], start['y'])
                wait_for(lambda: hw()['points'] == points, 'Drag did not track the pointer back to its starting point')
                move(neighbor['x'] + 12, neighbor['y'] - 12)
                wait_for(lambda: hw()['points'] == clamped, 'Repeated drag movement did not update the point')
            finally:
                send('b 0')
            assert hw()['points'] == clamped and hw()['curveDirty'], 'Release lost the fan draft'
            results['dragUpdatesDraftAndClampsToNeighbor'] = True

            # Phase 3: verify numeric fine-tuning preserves raw PWM on Tab-only focus,
            # updates temp/duty independently, and capture island/notch views.
            click('hardware.paste')
            wait_for(lambda: ready() and hw()['points'] == points, 'Fixture reload failed')
            click('hardware.point.3')
            click('hardware.duty.3.input')
            subprocess.run(['wtype', '-k', 'Tab'], check=True)
            assert hw()['points'] == points, 'Focusing a rounded duty field altered raw PWM'
            click('hardware.point.3')
            field('hardware.temp.3', 57)
            tuned = list(points)
            tuned[3] = dict(points[3], temp=57)
            assert hw()['points'] == tuned, 'Temperature field changed the raw PWM or a different point'
            field('hardware.duty.3', 47)
            tuned[3]['pwm'] = 120
            assert hw()['points'] == tuned and hw()['curveDirty'], 'Duty field did not update the selected point'
            assert Hardware.status()['profiles'] == before['profiles'], 'Numeric edits wrote a hardware curve'
            results['selectedPointNumericFineTuning'] = True
            for style in ('island', 'notch'):
                ipc('island', 'setStyle', style)
                reveal('hardware.graph')
                capture('hardware-fan-curve-' + style + '.png')

            # Phase 4: verify pointer click cycling and keyboard Tab/Arrow handling
            # when two curve handles share the same coordinates.
            coincident = list(points)
            coincident[4] = dict(points[3])
            subprocess.run(['wl-copy', '--', json.dumps(dict(document, points=coincident))], check=True)
            click('hardware.paste')
            wait_for(lambda: ready() and hw()['points'] == coincident, 'Coincident fixture paste failed')
            click('hardware.point.2')
            click('hardware.point.3')
            first_pick = hw()['selectedPoint']
            click('hardware.point.3')
            second_pick = hw()['selectedPoint']
            assert {first_pick, second_pick} == {3, 4} and hw()['points'] == coincident, 'Repeated clicks did not cycle coincident points'
            results['pointerReachesCoincidentPoints'] = True

            click('hardware.point.2')
            for index in (3, 4):
                subprocess.run(['wtype', '-k', 'Tab'], check=True)
                wait_for(lambda: hw()['selectedPoint'] == index, f'Tab did not reach point {index + 1}')
                assert hw()['points'] == coincident, 'Tabbing changed the curve'
            subprocess.run(['wtype', '-k', 'Right'], check=True)
            separated = list(coincident)
            separated[4] = dict(points[3], temp=56)
            wait_for(lambda: hw()['points'] == separated, 'Right arrow did not move the focused coincident point')
            subprocess.run(['wtype', '-M', 'shift', '-k', 'Tab', '-m', 'shift'], check=True)
            wait_for(lambda: hw()['selectedPoint'] == 3, 'Shift+Tab did not return to the earlier point')
            results['keyboardReachesAndEditsCoincidentPoints'] = True

            # Phase 5: verify preset Load round-trip, cross-fan paste into GPU,
            # invalid clipboard rejection, error clearing, and zero hardware writes.
            # Restore the original draft coordinates with the saved preset.
            click('hardware.load')
            wait_for(lambda: ready() and hw()['receipt'].startswith('Curve loaded'), 'Load failed')
            assert hw()['points'] == original_curve['points'] and hw()['curveDirty']
            click('hardware.discard')
            subprocess.run(['wl-copy', '--', copied], check=True)
            results['saveLoadRoundTrip'] = True
            click('hardware.fan.GPU')
            click('hardware.paste')
            wait_for(lambda: ready() and hw()['curveDirty'], 'Paste failed')
            assert hw()['points'] == original_curve['points']
            assert hw()['fan'] == 'GPU'
            results['pasteIntoSelectedFanDraft'] = True
            draft = hw()['points']
            subprocess.run(['wl-copy', '--', 'invalid fan JSON'], check=True)
            click('hardware.paste')
            wait_for(lambda: ready() and hw()['error'], 'Bad clipboard was accepted')
            assert hw()['points'] == draft and hw()['curveDirty']
            results['invalidPastePreservesDraft'] = True
            click('hardware.discard')
            click('hardware.fan.CPU')
            # A successful Copy clears the previous error.
            click('hardware.copy')
            wait_for(lambda: ready() and not hw()['error'], 'Copy failed')
            results['bothAppearances'] = True
            after = Hardware.status()
            results['hardwareUnchanged'] = all(after[k] == before[k] for k in ('effect', 'rgb', 'rgb2', 'speed', 'brightness', 'profiles', 'activeProfile'))
            assert results['hardwareUnchanged']
    except Exception:
        print(json.dumps(hw(), indent=2), flush=True)
        capture('hardware-fan-curve-failure.png')
        raise
    finally:
        # Restore saved preset file, clipboard contents, style/collapse, cursor, and focus.
        if saved_preset is None:
            preset.unlink(missing_ok=True)
        else:
            preset.write_bytes(saved_preset)
        if mime:
            subprocess.run(['wl-copy', '--type', mime], input=clipboard, check=True)
        else:
            subprocess.run(['wl-copy', '--clear'], check=True)
        ipc('island', 'setStyle', original['style'])
        ipc('island', 'collapse')
        if pointer:
            send(f'm {cursor["x"]} {cursor["y"]}')
            pointer.stdin.close(); pointer.wait(timeout=3)
        focus(focused)
        (ROOT / 'review-assets/hardware-fan-curve-verification.json').write_text(json.dumps(results, indent=2) + '\n')
    print(json.dumps(results, indent=2))


if __name__ == '__main__':
    main()
