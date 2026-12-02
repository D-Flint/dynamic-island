"""Render installed island QML with isolated state and synthetic agent phases.

Uses a separate temporary Quickshell, briefly overlaying the live desktop. Redirects
all island state files and replaces the telemetry child with a silent fixture.
Makes no provider requests or media/hardware writes. Saves labelled synthetic
captures and verification JSON; always terminates its preview process.
"""
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix='island-idle-preview-') as tmp:
    # Stage the installed plugin with redirected state files, disabled live
    # popup/history hooks, isolated reduceMotion preferences, and a sleeping
    # AgentStatus stub.
    base = Path(tmp)
    shell = Path('/usr/share/omarchy/shell')
    for item in shell.iterdir():
        if item.is_dir():
            (base / item.name).symlink_to(item, target_is_directory=True)
    plugin = base / 'fixture'
    shutil.copytree(Path.home() / '.config/omarchy/plugins/d-flint.osd', plugin)
    for name in ('Osd.qml', 'TimerState.qml', 'NotificationState.qml', 'IslandPreferences.qml'):
        path = plugin / name
        path.write_text(path.read_text().replace('Quickshell.env("HOME") + "/.local/state/omarchy/', '"' + tmp + '/state/'))
    # Keep unrelated battery/brightness events and live notification delivery
    # from taking priority over the synthetic lifecycle being exercised.
    osd = plugin / 'Osd.qml'
    osd.write_text(osd.read_text().replace('function open(payloadJson) {', 'function open(payloadJson) { return;'))
    notify_state = plugin / 'NotificationState.qml'
    notify_state.write_text(notify_state.read_text().replace('function syncHistory() {', 'function syncHistory() { return;'))
    (base / 'state').mkdir()
    (base / 'state/island.json').write_text(json.dumps({'style':'island','display':'follow','reduceMotion':True,'preferredCategory':'auto','placement':'left'}))
    (plugin / 'AgentStatus.py').write_text('import time\ntime.sleep(120)\n')
    # Write a wrapper ShellRoot with a probe IPC handler to inject synthetic
    # agentSnapshots phases and switch between island and notch styles.
    (base / 'shell.qml').write_text('''import QtQuick
import Quickshell
import Quickshell.Io
import "fixture" as Plugin
ShellRoot {
  Plugin.Osd { id: island; barClockLabel: "SYNTHETIC 12:00" }
  IpcHandler {
    target: "probe"
    function phase(value: string): string {
      island.agentSnapshots = [{provider: "codex", providerLabel: "SYNTHETIC Codex", sessionId: "idle-clock-fixture", phase: value}]
      return "ok"
    }
    function style(value: string): string { island.setStyle(value); return "ok" }
    function state(): string { return JSON.stringify({kinds: island.clusterModel.visible, count: island.agentCluster.total, rows: island.compactAgentRows.length, providers: island.agentProviders, clock: island.clockText, style: island.appearance}) }
  }
}''')
    log = (base / 'log').open('w+')
    # Launch the temporary preview Quickshell and poll until its IPC responds.
    process = subprocess.Popen(['qs', '-p', str(base / 'shell.qml'), '--no-color'], stdout=log, stderr=subprocess.STDOUT)
    def ipc(method, *args):
        return subprocess.check_output(['qs','ipc','-p',str(base/'shell.qml'),'call','probe',method,*args], stderr=subprocess.DEVNULL, text=True).strip()
    checks = []
    try:
        for attempt in range(30):
            time.sleep(.1)
            if process.poll() is not None:
                log.seek(0)
                raise RuntimeError(log.read())
            try:
                ipc('state')
                break
            except subprocess.CalledProcessError:
                pass
        for appearance in ('island','notch'):
            # Step through active and idle agent phases in both appearances,
            # asserting clock fallback on idle and capturing grim screenshots.
            ipc('style',appearance)
            for phase in ('working','ready','working','waiting','ready','error','interrupted','inactive'):
                ipc('phase',phase)
                time.sleep(.2)
                result = json.loads(ipc('state'))
                active = phase in ('working','waiting','error')
                assert result['kinds'] == (['agents'] if active else ['clock']), result
                assert result['rows'] == (1 if active else 0), result
                assert result['count'] == 1, result
                assert result['providers'] == (['codex'] if active else []), result
                checks.append(appearance + ': ' + phase)
                if phase == 'ready':
                    output = ROOT/'review-assets'/('idle-clock-SYNTHETIC-'+appearance+'.png')
                    view = json.loads(subprocess.check_output(['qs','ipc','-p',str(base/'shell.qml'),'call','island','state']))
                    monitor = next(m for m in json.loads(subprocess.check_output(['hyprctl','monitors','-j'])) if m['name'] == view['screenName'])
                    geometry = f"{round(monitor['x'] + view['clusterX'] - 4)},{round(monitor['y'] + view['clusterY'])} {round(view['clusterWidth'] + 8)}x40"
                    subprocess.run(['grim','-g',geometry,str(output)],check=True)
        (ROOT/'review-assets/idle-clock-verification.json').write_text(json.dumps({'checks':checks,'synthetic':True,'limitations':['Separate Quickshell renders installed plugin with isolated preferences and synthetic lifecycle; production Codex is working during verification.']},indent=2)+'\n')
        print('PASS: installed QML renders clock for open idle sessions and resumes work/attention in both appearances')
    finally:
        # Always terminate the preview shell and report any logged QML errors.
        process.terminate()
        process.wait(timeout=5)
        log.seek(0)
        errors = [line for line in log.read().splitlines() if 'ERROR' in line or 'ReferenceError' in line or 'TypeError' in line]
        if errors:
            print('\n'.join(errors[:12]))
