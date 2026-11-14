"""Verify fan clipboard/preset controls with real input and no ASUS writes."""
import json
import math
from pathlib import Path
import subprocess
import sys
import tempfile
import time

from live_bar_controls import ROOT, focus, ipc, state, wait_for

sys.path.insert(0, str(ROOT))
import Hardware


def main():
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
                if command.startswith('m '):
                    _, x, y = command.split()
                    command = f'm {int(x) - min_x} {int(y) - min_y}'
                pointer.stdin.write(command + '\n'); pointer.stdin.flush()
                assert pointer.stdout.readline().strip() == 'ok'

            def hw():
                return state()['hardware']

            def ready():
                return hw()['ready'] and not hw()['busy']

            def click(name):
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
                print('CLICK', name, target, 'panel', s['panelX'], s['panelY'], s['height'], 'expanded', s['expanded'], flush=True)
                send(f'm {monitor["x"] + round(target["x"])} {monitor["y"] + round(target["y"])}')
                time.sleep(.25)
                # Scrolling and the spring can still change a control's
                # position after entering it. Resolve its center again.
                target = state()['hardware']['targets'][name]
                send(f'm {monitor["x"] + round(target["x"])} {monitor["y"] + round(target["y"])}')
                send('b 1'); time.sleep(.05); send('b 0'); time.sleep(.15)

            def field(name, value):
                click(name + '.input')
                subprocess.run(['wtype', '-M', 'ctrl', '-k', 'a', '-m', 'ctrl', str(value), '-k', 'Tab'], check=True)
                time.sleep(.15)

            def capture(name):
                time.sleep(.4)
                s = state()
                geometry = f'{monitor["x"] + math.floor(s["panelX"])},{monitor["y"] + math.floor(s["panelY"])} {math.ceil(s["targetWidth"])}x{math.ceil(s["height"])}'
                subprocess.run(['grim', '-g', geometry, str(ROOT / 'review-assets' / name)], check=True)

            ipc('island', 'openCategory', 'hardware')
            wait_for(ready, 'Hardware did not load')
            time.sleep(1.5)
            click('hardware.fans')
            click('hardware.profile.' + profile)
            click('hardware.fan.CPU')
            original_curve = {'points': hw()['points'], 'enabled': before['profiles'][profile]['CPU']['enabled']}
            click('hardware.copy')
            wait_for(lambda: ready() and hw()['receipt'] == 'Fan curve copied.', 'Copy failed')
            copied = subprocess.check_output(['wl-paste', '--no-newline'], text=True)
            document = json.loads(copied)
            assert document['points'] == original_curve['points']
            results['clipboardPreservesExactValues'] = True
            click('hardware.save')
            wait_for(lambda: ready() and hw()['receipt'].startswith('Preset saved:'), 'Save failed')
            assert json.loads(preset.read_text()) == document
            # Edit the draft, then restore it with the saved preset.
            field('hardware.temp.0', 21 if original_curve['points'][0]['temp'] != 21 else 22)
            assert hw()['curveDirty']
            click('hardware.load')
            wait_for(lambda: ready() and hw()['receipt'].startswith('Curve loaded'), 'Load failed')
            assert hw()['points'] == original_curve['points'] and hw()['curveDirty']
            click('hardware.discard')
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
            # A successful Copy clears the error and keeps the receipt compact.
            for style in ('island', 'notch'):
                ipc('island', 'setStyle', style)
                time.sleep(.6)
                click('hardware.copy')
                wait_for(lambda: ready() and not hw()['error'], 'Copy failed')
                capture('hardware-transfer-' + style + '.png')
            results['bothAppearances'] = True
            after = Hardware.status()
            results['hardwareUnchanged'] = all(after[k] == before[k] for k in ('effect', 'rgb', 'rgb2', 'speed', 'brightness', 'profiles', 'activeProfile'))
            assert results['hardwareUnchanged']
    except Exception:
        print(json.dumps(hw(), indent=2), flush=True)
        capture('hardware-transfer-failure.png')
        raise
    finally:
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
        (ROOT / 'review-assets/hardware-transfer-verification.json').write_text(json.dumps(results, indent=2) + '\n')
    print(json.dumps(results, indent=2))


if __name__ == '__main__':
    main()
