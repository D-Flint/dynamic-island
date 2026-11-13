"""Exercise island controls through real Wayland input; restore ASUS settings.

RGB changes one channel briefly. Fan testing edits an inactive, disabled curve,
verifies exact D-Bus persistence, and restores it. Never stress heats the laptop.
"""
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
    # Use an inactive profile and preserve the selected fan's enabled state.
    profile = next(p for p in before['profiles'] if p != before['activeProfile'] and not before['profiles'][p]['CPU']['enabled'])
    previous = before['profiles'][profile]['CPU']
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
            wait_for(ready, 'Hardware controls did not load')
            time.sleep(1.6)
            if hw()['section'] != 'keyboard':
                click('hardware.keyboard')
            assert before['effect'] in ('Static', 'Pulse', 'Breathe'), 'Choose a color effect before this test'
            # Hold an unrelated fan draft while applying keyboard settings.
            click('hardware.fans')
            click('hardware.profile.' + profile)
            temperature = previous['points'][0]['temp'] + 1
            field('hardware.temp.0', temperature)
            fan_draft = hw()['points']
            click('hardware.keyboard')
            green = (before['rgb'][1] + 1) % 256
            field('hardware.color.0.1', green)
            if hw()['rgb'][1] != green:
                capture('hardware-input-failure.png')
                print(json.dumps({'hardware': hw(), 'state': {k: state()[k] for k in ('focusGrab', 'keyboardMode', 'panelOpen')}}, indent=2), flush=True)
            assert hw()['rgb'][1] == green, 'RGB input did not edit draft'
            assert Hardware.status()['rgb'] == before['rgb'], 'RGB draft applied early'
            click('hardware.applyRgb')
            wait_for(lambda: ready() and hw()['receipt'], 'RGB apply failed: ' + hw()['error'])
            applied = Hardware.status()
            assert applied['rgb'][1] == green
            assert applied['profiles'] == before['profiles'], 'RGB modified fans'
            assert hw()['curveDirty'] and hw()['points'] == fan_draft, 'RGB apply discarded fan draft'
            results['rgbApplyPreservesFanDraft'] = True
            field('hardware.color.0.1', before['rgb'][1])
            click('hardware.applyRgb')
            wait_for(lambda: ready() and hw()['receipt'], 'RGB restore failed')
            results['rgbDraftAndApply'] = True
            results['rgbDoesNotChangeFans'] = True
            capture('hardware-keyboard-live.png')

            # Hold an unrelated RGB draft while applying the existing fan draft.
            keyboard_draft_green = (before['rgb'][1] + 2) % 256
            field('hardware.color.0.1', keyboard_draft_green)
            click('hardware.fans')
            assert hw()['fan'] == 'CPU'
            assert hw()['curveDirty'] and hw()['points'][0]['temp'] == temperature
            assert Hardware.status()['profiles'] == before['profiles'], 'Fan draft applied early'
            click('hardware.applyCurve')
            wait_for(lambda: ready() and not hw()['curveDirty'] and hw()['receipt'], 'Fan apply failed: ' + hw()['error'])
            after = Hardware.status()
            assert after['profiles'][profile]['CPU']['points'][0]['temp'] == temperature
            assert not after['profiles'][profile]['CPU']['enabled'], 'Disabled curve unexpectedly enabled'
            assert after['activeProfile'] == before['activeProfile'], 'Editing changed active profile'
            expected = json.loads(json.dumps(before['profiles']))
            expected[profile]['CPU']['points'][0]['temp'] = temperature
            assert after['profiles'] == expected, 'Fan write affected other curves'
            assert after['rgb'] == before['rgb'], 'Fan write changed RGB'
            assert hw()['rgb'][1] == keyboard_draft_green, 'Fan apply discarded RGB draft'
            results['fanApplyPreservesRgbDraft'] = True
            results['fanDraftAndExactPersistence'] = True
            results['fanProfileAndKeyboardIsolation'] = True
            field('hardware.temp.0', previous['points'][0]['temp'])
            click('hardware.applyCurve')
            wait_for(lambda: ready() and not hw()['curveDirty'] and hw()['receipt'], 'Fan restore failed')
            click('hardware.enableCurve')
            click('hardware.applyCurve')
            wait_for(lambda: ready() and not hw()['curveDirty'], 'Enabling inactive curve failed')
            assert Hardware.status()['profiles'][profile]['CPU']['enabled']
            capture('hardware-custom-enabled-live.png')
            click('hardware.bios')
            capture('hardware-bios-click-live.png')
            wait_for(lambda: ready() and not Hardware.status()['profiles'][profile]['CPU']['enabled'], 'BIOS curve restore failed')
            results['customEnableAndBiosRestore'] = True
            for selected_fan in ('GPU', 'MID', 'CPU'):
                click('hardware.fan.' + selected_fan)
                assert hw()['points'] == before['profiles'][profile][selected_fan]['points']
            results['allThreeFanEditors'] = True
            # Reveal the top of the fan page for the review capture.
            click('hardware.keyboard')
            field('hardware.color.0.1', before['rgb'][1])
            click('hardware.fans')
            for _ in range(10): send('s -100')
            time.sleep(.3)
            capture('hardware-fans-live.png')
            # The same permanent tab is present in notch appearance.
            ipc('island', 'setStyle', 'notch')
            time.sleep(.5)
            assert 'hardware' in state()['categoryTabs'] and state()['contentView'] == 'hardware'
            capture('hardware-notch-live.png')
            results['bothAppearances'] = True
    finally:
        # Restore through ASUS's public bridge even if a UI assertion failed.
        current = Hardware.status()
        if any(current[k] != before[k] for k in ('effect', 'rgb', 'rgb2', 'speed', 'brightness')):
            Hardware.execute(dict(action='rgb', **{k: before[k] for k in ('effect', 'rgb', 'rgb2', 'speed', 'brightness')}))
        if current['profiles'][profile]['CPU'] != previous:
            Hardware.execute(dict(action='curve', profile=profile, fan='CPU', **previous))
        final = Hardware.status()
        results['originalHardwareRestored'] = all(final[k] == before[k] for k in ('effect', 'rgb', 'rgb2', 'speed', 'brightness', 'profiles', 'activeProfile'))
        ipc('island', 'setStyle', original['style'])
        ipc('island', 'collapse')
        if pointer:
            send(f'm {cursor["x"]} {cursor["y"]}')
            pointer.stdin.close(); pointer.wait(timeout=3)
        focus(focused)
        (ROOT / 'review-assets/hardware-verification.json').write_text(json.dumps(results, indent=2) + '\n')
    assert results['originalHardwareRestored']
    print(json.dumps(results, indent=2))


if __name__ == '__main__':
    main()
