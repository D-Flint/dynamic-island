"""Exercise island controls through real Wayland input; restore ASUS settings.

RGB changes one channel briefly. Fan testing edits an inactive, disabled curve,
verifies exact D-Bus persistence, and restores it. Never stress heats the laptop.
Pass --keyboard-color to check the graphical picker and reset with no fan writes.
Pass --keyboard-brightness to check Static dimming and isolate it from fan and Slash edits.
Pass --slash to verify the lid light's controls and restore its original settings.
"""
import argparse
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


def current_settings():
    """Read and normalize the live ASUS hardware state via the Hardware bridge."""
    return Hardware.keyboard_intent(Hardware.status())


def main(color_only=False, slash_only=False, brightness_only=False):
    """Run live Wayland hardware UI checks in the requested mode and restore state."""
    # Snapshot island, ASUS hardware, monitor layout, pointer, and focus state.
    original = state()
    before = current_settings()
    keyboard_keys = (*Hardware.RGB_FIELDS, 'brightnessPercent')
    restore_keyboard = {key: before[key] for key in keyboard_keys if key in before}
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
    # The brightness check only drafts a curve. The broader check applies one.
    profile = before['activeProfile'] if brightness_only else None
    if not (color_only or slash_only or brightness_only):
        profile = next(p for p in before['profiles']
                       if p != before['activeProfile'] and not before['profiles'][p]['CPU']['enabled'])
    previous = before['profiles'][profile]['CPU'] if profile else None
    pointer = None
    results = {}
    if slash_only:
        assert before['slash'], 'Slash light unavailable'
    try:
        # Build and start a scroll-capable Wayland virtual pointer for UI gestures.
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
                """Send one virtual-pointer command (offsetting moves by min_x/min_y)."""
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

            def click(name, x_fraction=.5, y_fraction=.5):
                """Scroll target control into view if needed and click at fractional offset."""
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
                x = target['x'] + target['width'] * (x_fraction - .5)
                y = target['y'] + target['height'] * (y_fraction - .5)
                send(f'm {monitor["x"] + round(x)} {monitor["y"] + round(y)}')
                send('b 1'); time.sleep(.05); send('b 0'); time.sleep(.15)

            def field(name, value, finish='Tab'):
                """Focus a text field, select all, type value via wtype, and commit."""
                click(name + '.input')
                subprocess.run(['wtype', '-M', 'ctrl', '-k', 'a', '-m', 'ctrl', str(value), '-k', finish], check=True)
                time.sleep(.15)

            def capture(name):
                """Capture a grim screenshot of the expanded island panel into review-assets."""
                time.sleep(.4)
                s = state()
                geometry = f'{monitor["x"] + math.floor(s["panelX"])},{monitor["y"] + math.floor(s["panelY"])} {math.ceil(s["targetWidth"])}x{math.ceil(s["height"])}'
                subprocess.run(['grim', '-g', geometry, str(ROOT / 'review-assets' / name)], check=True)

            # Open the Hardware hub category and wait for initial bridge sync.
            ipc('island', 'openCategory', 'hardware')
            wait_for(ready, 'Hardware controls did not load')
            time.sleep(1.6)
            if slash_only:
                # Slash-only mode: verify lid-light power toggle, mode, brightness, and isolation.
                click('hardware.slash')
                assert hw()['section'] == 'slash', 'Slash light tab did not open'
                original_slash = before['slash']

                def verify_off():
                    """Assert Slash mode and brightness controls disable while power is off."""
                    targets = hw()['targets']
                    assert not targets['hardware.slash.brightness']['enabled']
                    assert not targets['hardware.slash.mode']['enabled']
                    results['adjustmentsDisabledWhileOff'] = True

                def check_slash(key, expected):
                    """Wait for ASUS readback and island snapshot to agree on a Slash field."""
                    wait_for(lambda: ready() and Hardware.status()['slash'][key] == expected,
                             f'Slash {key} did not reach ASUS')
                    assert hw()['snapshot']['slash'][key] == expected, hw()['error']
                    results[key] = expected

                # Exercise both power states and test brightness and effect while enabled.
                if not original_slash['enabled']:
                    verify_off()
                click('hardware.slash.enabled')
                check_slash('enabled', not original_slash['enabled'])
                if not original_slash['enabled']:
                    results['turnedOn'] = True
                else:
                    results['turnedOff'] = True
                    click('hardware.slash.enabled')
                    check_slash('enabled', True)
                click('hardware.slash.mode')
                mode = 'Static' if original_slash['mode'] != 'Static' else 'Bounce'
                click('hardware.slash.mode.' + mode)
                check_slash('mode', mode)

                slider_name = 'hardware.slash.brightness'
                click(slider_name, .42 if original_slash['brightness'] > 128 else .7)
                wait_for(lambda: ready() and Hardware.status()['slash']['brightness'] != original_slash['brightness'],
                         'Slash brightness did not reach ASUS')
                check_slash('brightness', hw()['snapshot']['slash']['brightness'])
                capture('hardware-slash-live.png')
                ipc('island', 'setStyle', 'notch')
                wait_for(lambda: state()['style'] == 'notch' and hw()['section'] == 'slash',
                         'Slash controls did not stay open in Notch')
                assert hw()['targets']['hardware.slash.brightness']['enabled']
                click('hardware.slash.mode')
                assert 'hardware.slash.mode.Buzzer' in hw()['targets'], 'Animation list did not open in Notch'
                capture('hardware-slash-notch-live.png')
                click('hardware.slash.mode')
                # Restore the adjustable properties while the light is still on.
                for setting in ('mode', 'brightness'):
                    Hardware.execute(dict(action='slash', setting=setting, value=original_slash[setting]))
                click('hardware.slash.enabled')
                check_slash('enabled', False)
                verify_off()
                results['turnedOff'] = True
                if not original_slash['enabled']:
                    assert results['turnedOn']
                current = Hardware.status()
                results['keyboardAndFanIsolation'] = all(current[key] == before[key] for key in
                    ('effect', 'rgb', 'rgb2', 'speed', 'brightness', 'profiles', 'activeProfile'))
                assert results['keyboardAndFanIsolation']
                return
            if hw()['section'] != 'keyboard':
                click('hardware.keyboard')
            assert before['effect'] in ('Static', 'Pulse', 'Breathe'), 'Choose a color effect before this test'
            if brightness_only:
                # Brightness-only mode: stage a fan draft, then check Static dimming,
                # live drag readback, shell restart persistence, and external updates.
                click('hardware.fans')
                click('hardware.profile.' + profile)
                # Endpoints let the draft change without crossing a neighbor.
                last = previous['points'][-1]['temp']
                index = 7 if last < 100 else 0
                temperature = last + 1 if index == 7 else previous['points'][0]['temp'] - 1
                if temperature < 20:
                    assert previous['points'][1]['temp'] > 20, 'No room for a fan draft'
                    temperature = 21
                click('hardware.point.' + str(index))
                field('hardware.temp.' + str(index), temperature)
                draft = hw()['points']
                assert hw()['curveDirty'], 'Fan draft did not load'
                click('hardware.keyboard')
                if hw()['effect'] != 'Static':
                    click('hardware.effect')
                    click('hardware.effect.Static')
                click('hardware.brightness.preset.40')
                wait_for(lambda: ready() and hw()['snapshot'].get('brightnessPercent') == 40,
                         '40% preset did not reach ASUS')
                color = hw()['rgb']
                assert any(color), 'Select a lit color before checking brightness'

                def readback(percent):
                    """Return raw hardware status when RGB and native brightness match percent."""
                    raw = Hardware.status()
                    expected = [(byte * percent + 50) // 100 for byte in color] if percent else color
                    return raw if raw['rgb'] == expected and raw['brightness'] == (3 if percent else 0) else None

                slider_name = 'hardware.brightness.slider'
                slider = hw()['targets'][slider_name]
                left = slider['x'] - slider['width'] / 2 + 13
                travel = slider['width'] - 26
                y = monitor['y'] + round(slider['y'])
                send(f'm {monitor["x"] + round(left + .40 * travel)} {y}')
                send('b 1')
                try:
                    send(f'm {monitor["x"] + round(left + .72 * travel)} {y}')
                    wait_for(lambda: hw()['brightnessPercent'] > 60, 'Pointer drag did not move the slider')
                    dragged = hw()['brightnessPercent']
                    wait_for(lambda: readback(dragged), 'ASUS brightness did not update during the drag')
                    assert hw()['targets'][slider_name]['pressed']
                finally:
                    send('b 0')
                results['readbackWhilePointerHeld'] = dragged
                field('hardware.brightness.percent', 37, 'Return')
                verified = wait_for(lambda: ready() and readback(37), 'Exact 37% did not reach ASUS')
                assert hw()['snapshot']['brightnessPercent'] == 37 and hw()['rgb'] == color
                assert hw()['curveDirty'] and hw()['points'] == draft, 'Brightness write discarded the fan draft'
                assert all(verified[key] == before[key] for key in ('profiles', 'activeProfile', 'slash'))
                results.update(screen=state()['screenName'], percent=37, originalRgb=color,
                               asusReadbackRgb=verified['rgb'], nativeBrightness=verified['brightness'],
                               fanDraftAndSlashPreserved=True)
                capture('hardware-keyboard-brightness-live.png')

                # A new shell can recover the saved percentage from the same ASUS readback.
                subprocess.run(['omarchy', 'restart', 'shell'], check=True)
                # The shell may answer its own IPC before the island plugin registers.
                wait_for(lambda: subprocess.run(['omarchy-shell', 'island', 'state'],
                                                capture_output=True).returncode == 0,
                         'Shell did not reload the island')
                ipc('island', 'openCategory', 'hardware')
                wait_for(lambda: ready() and hw()['snapshot'].get('brightnessPercent') == 37,
                         'Saved percentage did not return after restarting the shell')
                results['shellRestartRestoresPercent'] = True
                ipc('island', 'collapse')
                # Change the native brightness outside the bridge, leaving its saved intent in place.
                Hardware.set_property(verified['keyboard'], Hardware.AURA_INTERFACE, 'Brightness', 'u', 1)
                ipc('island', 'openCategory', 'hardware')
                wait_for(lambda: ready() and hw()['brightnessPercent'] == 33 and hw()['rgb'] == verified['rgb'],
                         'Reopening did not reveal the external change')
                results['reopeningShowsExternalChange'] = True
                return
            if color_only:
                # Color-only mode: test swatches, HEX entry, HSV plane picker, and reset.
                def capture_color(name):
                    """Move pointer clear of the picker button and save a screenshot."""
                    # Move off the picker so the selection state is visible.
                    button = hw()['targets']['hardware.pickColor.0']
                    send(f'm {monitor["x"] + round(button["x"] - 140)} {monitor["y"] + round(button["y"])}')
                    capture(name)

                def set_picker_open(opened):
                    """Toggle the inline color picker until its open state matches opened."""
                    def is_open():
                        return 'hardware.picker.0.plane' in hw()['targets']

                    if is_open() != opened:
                        click('hardware.pickColor.0')
                    wait_for(lambda: is_open() == opened, 'Color picker did not reach the requested state')

                # Swatches are available from the RGB tab with the picker closed.
                set_picker_open(False)
                click('hardware.picker.0.preset.purple')
                preset = [128, 0, 255]
                wait_for(lambda: ready() and current_settings()['rgb'] == preset, 'Preset color did not reach ASUS')
                assert hw()['rgb'] == preset
                results['presetRgb'] = preset
                capture_color('hardware-keyboard-overview-live.png')
                # Enter the code through real keyboard input and verify all three RGB bytes.
                set_picker_open(True)
                field('hardware.picker.0.hex', '#bb00ff')
                entered_rgb = [187, 0, 255]
                wait_for(lambda: ready() and current_settings()['rgb'] == entered_rgb, 'HEX color did not reach ASUS')
                assert hw()['rgb'] == entered_rgb
                results['enteredHexRgb'] = entered_rgb
                click('hardware.picker.0.hue')
                click('hardware.picker.0.plane', .75, .25)
                chosen = hw()['rgb']
                assert 0 < chosen[0] < 90 and chosen[1] > 140 and chosen[2] > 140, chosen
                wait_for(lambda: ready() and current_settings()['rgb'] == chosen, 'Picker color did not reach ASUS')
                results['pickerApplied'] = True
                results['screen'] = state()['screenName']
                results['pickedRgb'] = chosen
                capture_color('hardware-keyboard-editor-live.png')
                click('hardware.resetColor.0')
                wait_for(lambda: ready() and current_settings()['rgb'] == [255, 0, 0], 'Reset color did not reach ASUS')
                assert hw()['rgb'] == [255, 0, 0]
                applied = current_settings()
                assert all(applied[key] == before[key] for key in ('rgb2', 'effect', 'brightness', 'speed', 'profiles', 'activeProfile'))
                results['resetAppliedAndPreservedOtherSettings'] = True
                results['resetRgb'] = applied['rgb']
                set_picker_open(False)
                return
            # Hold an unrelated fan draft while applying keyboard settings.
            click('hardware.fans')
            click('hardware.profile.' + profile)
            click('hardware.point.0')
            temperature = previous['points'][0]['temp'] + 1
            field('hardware.temp.0', temperature)
            fan_draft = hw()['points']
            click('hardware.keyboard')
            # Precision controls share the inline editor with the graphical picker.
            click('hardware.pickColor.0')
            # A real, held drag must apply before release and retain its latest
            # value after many moves, without disabling the pressed slider.
            slider_name = 'hardware.slider.0.1'
            click('hardware.color.0.1.input')  # Reveal the channel row.
            slider = hw()['targets'][slider_name]
            left = slider['x'] - slider['width'] / 2 + 13
            travel = slider['width'] - 26
            y = monitor['y'] + round(slider['y'])
            def move_slider(value):
                """Move the virtual pointer to the green slider position for value (0..255)."""
                send(f'm {monitor["x"] + round(left + value / 255 * travel)} {y}')
            move_slider(before['rgb'][1])
            send('b 1')
            try:
                observed = set()
                for value in range(40, 181, 4):
                    move_slider(value)
                    time.sleep(.012)
                    assert hw()['targets'][slider_name]['pressed'], 'RGB write interrupted drag'
                    assert hw()['targets'][slider_name]['enabled'], 'RGB write disabled slider'
                    if value in (80, 120, 160):
                        observed.add(current_settings()['rgb'][1])
                assert len(observed) > 1, 'RGB did not keep updating during continuous movement'
                held_value = hw()['rgb'][1]
                wait_for(lambda: current_settings()['rgb'][1] == held_value, 'No RGB update before pointer release')
                assert hw()['targets'][slider_name]['pressed'], 'Slider released before hardware update'
                results['rgbUpdatesWhileDragging'] = True
                for value in range(180, 81, -3):
                    move_slider(value)
                    time.sleep(.006)
                final_value = hw()['rgb'][1]
            finally:
                send('b 0')
            wait_for(lambda: ready() and current_settings()['rgb'][1] == final_value, 'Final drag value was lost')
            assert hw()['rgb'][1] == final_value, 'Old acknowledgement overwrote latest RGB value'
            results['rapidDragKeepsLatestValue'] = True
            # Verify numeric RGB channel entry and brightness updates auto-apply cleanly.
            green = (before['rgb'][1] + 1) % 256
            field('hardware.color.0.1', green)
            if hw()['rgb'][1] != green:
                capture('hardware-input-failure.png')
                print(json.dumps({'hardware': hw(), 'state': {k: state()[k] for k in ('focusGrab', 'keyboardMode', 'panelOpen')}}, indent=2), flush=True)
            assert hw()['rgb'][1] == green, 'RGB input did not edit draft'
            wait_for(lambda: ready() and current_settings()['rgb'][1] == green, 'Automatic RGB update failed: ' + hw()['error'])
            applied = current_settings()
            assert applied['rgb'][1] == green
            assert applied['profiles'] == before['profiles'], 'RGB modified fans'
            assert hw()['curveDirty'] and hw()['points'] == fan_draft, 'RGB apply discarded fan draft'
            results['rgbApplyPreservesFanDraft'] = True
            field('hardware.color.0.1', before['rgb'][1])
            wait_for(lambda: ready() and current_settings()['rgb'] == before['rgb'], 'RGB restore failed')
            results['rgbFieldsApplyAutomatically'] = True
            results['rgbDoesNotChangeFans'] = True
            if before['effect'] == 'Static':
                percent = 40 if before.get('brightnessPercent') != 40 else 60
                field('hardware.brightness.percent', percent)
                wait_for(lambda: ready() and current_settings().get('brightnessPercent') == percent,
                         'Brightness did not apply automatically')
            else:
                changed_brightness = (before['brightness'] + 1) % 4
                click('hardware.brightness.' + str(changed_brightness))
                wait_for(lambda: ready() and Hardware.status()['brightness'] == changed_brightness,
                         'Brightness did not apply automatically')
            results['brightnessAppliesAutomatically'] = True
            capture('hardware-keyboard-live.png')

            # Applying the fan draft must preserve the automatically applied RGB.
            keyboard_draft_green = (before['rgb'][1] + 2) % 256
            field('hardware.color.0.1', keyboard_draft_green)
            wait_for(lambda: ready() and current_settings()['rgb'][1] == keyboard_draft_green, 'Keyboard update failed')
            click('hardware.fans')
            assert hw()['fan'] == 'CPU'
            assert hw()['curveDirty'] and hw()['points'][0]['temp'] == temperature
            assert Hardware.status()['profiles'] == before['profiles'], 'Fan draft applied early'
            click('hardware.applyCurve')
            wait_for(lambda: ready() and not hw()['curveDirty'] and hw()['receipt'], 'Fan apply failed: ' + hw()['error'])
            after = current_settings()
            assert after['profiles'][profile]['CPU']['points'][0]['temp'] == temperature
            assert not after['profiles'][profile]['CPU']['enabled'], 'Disabled curve unexpectedly enabled'
            assert after['activeProfile'] == before['activeProfile'], 'Editing changed active profile'
            expected = json.loads(json.dumps(before['profiles']))
            expected[profile]['CPU']['points'][0]['temp'] = temperature
            assert after['profiles'] == expected, 'Fan write affected other curves'
            assert after['rgb'][1] == keyboard_draft_green, 'Fan write changed RGB'
            assert hw()['rgb'][1] == keyboard_draft_green, 'Fan apply discarded RGB draft'
            results['fanApplyPreservesLiveRgb'] = True
            results['fanDraftAndExactPersistence'] = True
            results['fanProfileAndKeyboardIsolation'] = True
            # Verify enabling/disabling custom curve via BIOS button and cycling all fans.
            click('hardware.point.0')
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
            # Switching back closes the color editor, so reopen it to restore RGB.
            click('hardware.keyboard')
            click('hardware.pickColor.0')
            field('hardware.color.0.1', before['rgb'][1])
            wait_for(lambda: ready() and current_settings()['rgb'] == before['rgb'], 'Keyboard restore failed')
            # Reveal the top of the fan page for the review capture.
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
        current = current_settings()
        if slash_only and current['slash'] != before['slash']:
            # Restore the adjustable properties with power on, then match the saved power state.
            if any(current['slash'][key] != before['slash'][key] for key in ('mode', 'brightness')):
                Hardware.execute(dict(action='slash', setting='enabled', value=True))
                for setting in ('mode', 'brightness'):
                    Hardware.execute(dict(action='slash', setting=setting, value=before['slash'][setting]))
            Hardware.execute(dict(action='slash', setting='enabled', value=before['slash']['enabled']))
        if brightness_only or any(current.get(key) != before.get(key) for key in keyboard_keys):
            Hardware.execute(dict(action='rgb', **restore_keyboard))
        if profile and not brightness_only and current['profiles'][profile]['CPU'] != previous:
            Hardware.execute(dict(action='curve', profile=profile, fan='CPU', **previous))
        # Verify full hardware restoration, reset island/pointer/focus, and save evidence.
        final = current_settings()
        results['originalHardwareRestored'] = all(final.get(key) == before.get(key)
                                                 for key in (*keyboard_keys, 'profiles', 'activeProfile', 'slash'))
        ipc('island', 'setStyle', original['style'])
        ipc('island', 'collapse')
        if pointer:
            send(f'm {cursor["x"]} {cursor["y"]}')
            pointer.stdin.close(); pointer.wait(timeout=3)
        focus(focused)
        evidence = ('hardware-slash-verification.json' if slash_only else
                    'hardware-keyboard-brightness-verification.json' if brightness_only else
                    'hardware-keyboard-layout-verification.json' if color_only else 'hardware-verification.json')
        (ROOT / 'review-assets' / evidence).write_text(json.dumps(results, indent=2) + '\n')
        assert results['originalHardwareRestored']
        print(json.dumps(results, indent=2))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--keyboard-color', action='store_true')
    mode.add_argument('--keyboard-brightness', action='store_true')
    mode.add_argument('--slash', action='store_true')
    args = parser.parse_args()
    main(color_only=args.keyboard_color, slash_only=args.slash, brightness_only=args.keyboard_brightness)
