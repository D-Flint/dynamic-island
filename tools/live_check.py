"""Verify live Dynamic Island styles, notifications, text wrapping, expiry, and motion.

Exercises the installed plugin via omarchy-shell IPC and grim screenshots,
reusing verify_motion from tools/verify.py, and restores the original style.
"""
import json, subprocess, time
from pathlib import Path

# Live shell IPC helpers and tightly cropped screenshot capture for the island layer.
def ipc(*a): return subprocess.check_output(['omarchy-shell',*a],text=True).strip()
def state(): return json.loads(ipc('island','state'))
def shot(name):
    """Capture a grim screenshot cropped to the dynamic-island layer surface height."""
    layers = json.loads(subprocess.check_output(['hyprctl', 'layers', '-j'], text=True))
    layer = next(layer for display in layers.values() for level in display['levels'].values() for layer in level if layer['namespace'] == 'dynamic-island')
    height = min(layer['h'], int(state()['height'] + 4.999))
    geometry = f"{layer['x']},{layer['y']} {layer['w']}x{height}"
    subprocess.run(['grim', '-g', geometry, str(Path('review-assets') / (name + '.png'))], check=True)
# Snapshot initial style and DND setting so cleanup leaves the desktop unchanged.
original=state()['style']; dnd=ipc('notifications','isDnd')
summary='Island readability verification'
try:
    # Verify compact/expanded geometry and clock/pin indicators in both styles.
    for style in ('notch','island'):
        ipc('island','setStyle',style); ipc('island','collapse'); time.sleep(.5); shot('final-'+style+'-compact')
        ipc('island','expand'); time.sleep(.5); shot('final-'+style+'-expanded')
        assert state()['clock'] and state()['pinned']
        ipc('island','collapse')
    # Exercise actual forwarding only if notifications are already enabled.
    if dnd=='off':
        subprocess.run(['notify-send','--transient','-a','Island check',summary,'A longer notification should remain comfortable to read. The title and message wrap inside the glass capsule, with enough room for the clock and clear actions below.'],check=True)
        time.sleep(.5)
        assert state()['notification'] and state()['event']
        ipc('island','expand'); time.sleep(.4)
        assert not state()['eventTimerRunning']
        shot('final-notification'); print('notification',json.dumps(state()))
        ipc('island','collapse'); ipc('notifications','dismiss',summary)
    # Send synthetic long OSD notifications to verify wrapping and pin-paused expiry in both styles.
    payload=json.dumps(dict(kind='notification',app='Readability check',message='A longer notification title that needs several lines without hiding the important words',detail='The message wraps clearly inside the capsule. Reading pauses while pinned or hovered, and resumes afterward. The clock stays visible in the upper corner. '*3,duration=1200))
    for style in ('notch','island'):
        ipc('island','setStyle',style); ipc('osd','show',payload); ipc('island','expand'); time.sleep(.4)
        s=state(); assert s['titleLines']>1 and s['bodyLines']>1 and not s['eventTimerRunning']
        shot('final-'+style+'-long-notification'); print(style,json.dumps(s))
        ipc('island','collapse')
    # Short status event verifies expiry independent of notification reading time.
    ipc('osd','show',json.dumps(dict(message='Expiry check',duration=1200)))
    time.sleep(1.8); assert not state()['event']
    # Reuse only the motion helper; do not execute the DND/media checks.
    scope={}; exec(Path(__file__).with_name('verify.py').read_text().split('original_dnd =')[0],scope)
    scope['verify_motion']('expand'); scope['verify_motion']('collapse')
    assert ipc('notifications','isDnd')==dnd
    print('PASS: clock, both styles, wrapped text, pin pause, expiry, fixed surface and monotonic motion')
finally:
    # Dismiss any test notification, collapse the island, and restore the initial style.
    ipc('notifications','dismiss',summary)
    ipc('island','collapse'); ipc('island','setStyle',original)
    print('final',json.dumps(state()))
