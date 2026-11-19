"""Install this user-owned island plugin update, with reversible backups."""
from datetime import datetime
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import time


source = Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--restart-shell", action="store_true")
parser.add_argument("--clock-format", help="Set the clock host format")
args = parser.parse_args()
plugin = Path.home() / ".config/omarchy/plugins/d-flint.osd"
notification_service = Path.home() / ".config/omarchy/plugins/d-flint.notifications/Service.qml"
try:
    original_state = json.loads(subprocess.check_output(["omarchy-shell", "island", "state"], text=True, stderr=subprocess.DEVNULL))
except Exception:
    original_state = {"style": "island", "display": "follow"}
appearance = Path.home() / ".config/hypr/looknfeel.lua"
backup = source / "backups" / datetime.now().strftime("%Y%m%d-%H%M%S")
backup.mkdir(parents=True)
files = ("Lyrics.py", "CodexStatus.py", "AgentStatus.py", "codex-session.json", "i18n/en.json", "agent-logos/codex.svg", "agent-logos/agy.svg", "agent-logos/opencode.svg", "agent-logos/claude.svg", "agent-logos/agent.svg", "DisplayModel.js", "IslandModel.js", "OsdModel.js", "IslandButton.qml", "HubSurface.qml", "ConfigureShortcut.py", "MusicModel.js", "MusicView.qml", "CompactMediaTitle.qml", "AgentIcon.qml", "AgentProviderIcon.qml", "AgentView.qml", "NotificationView.qml", "PinnedPanel.qml", "TimerState.qml", "TimerView.qml", "TimerCompact.qml", "Hardware.py", "HardwareView.qml", "Osd.qml")
files += ("DisplayWindow.qml",)
files += ("AgentActivityRing.qml",)
files += ("SettingsView.qml",)
for name in files:
    target = plugin / name
    if target.exists():
        saved = backup / name
        saved.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(target, saved)
shutil.copy2(appearance, backup / "looknfeel.lua")
shutil.copy2(notification_service, backup / "Notifications.qml")
# Keep the calendar host and bar replacement reversible with the same backup.
shell_config = Path.home() / ".config/omarchy/shell.json"
clock_host = plugin.parent / "d-flint.island-clock"
shutil.copy2(shell_config, backup / "shell.json")
if clock_host.exists():
    shutil.copytree(clock_host, backup / "clock-host")
shutil.copytree(source / "clock-host", clock_host, dirs_exist_ok=True)
config = json.loads(shell_config.read_text())
center = config["bar"]["layout"]["center"]
for entry in center:
    if entry["id"] == "omarchy.clock":
        entry["id"] = "d-flint.island-clock"
    if entry["id"] == "d-flint.island-clock" and args.clock_format:
        entry["format"] = args.clock_format
shell_config.write_text(json.dumps(config, indent=2) + "\n")


begin = "-- BEGIN dynamic-island glass"
end = "-- END dynamic-island glass"
text = appearance.read_text()
block = begin + "\n" + (source / "glass.lua").read_text() + end
if begin in text and end in text:
    start = text.index(begin)
    finish = text.index(end, start) + len(end)
    text = text[:start] + block + text[finish:]
else:
    text = text.rstrip() + "\n\n" + block + "\n"
appearance.write_text(text)
subprocess.run(["hyprctl", "reload"], check=True)
errors = subprocess.check_output(["hyprctl", "configerrors"], text=True).strip()
if errors:
    shutil.copy2(backup / "looknfeel.lua", appearance)
    subprocess.run(["hyprctl", "reload"], check=True)
    raise RuntimeError("Hyprland rejected glass rule; restored config: " + errors)

# Supporting files first; QML is copied last and hot-reloads the plugin.
for name in files:
    (plugin / name).parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source / name, plugin / name)
shutil.copy2(source / "Notifications.qml", notification_service)
subprocess.run(["omarchy-shell", "shell", "rescanPlugins"], check=True)
if args.restart_shell:
    subprocess.run(["omarchy", "restart", "shell"], check=True)
for attempt in range(30):
    time.sleep(.25)
    state = subprocess.run(["omarchy-shell", "island", "state"], capture_output=True, text=True)
    if state.returncode == 0 and json.loads(state.stdout).get("uiRevision") == 36:
        for retry in range(10):
            try:
                result = subprocess.check_output(["omarchy-shell", "island", "setStyle", original_state.get("style", "island")], text=True)
                if result.strip() == "ok": break
            except Exception:
                pass
            time.sleep(.2)
        subprocess.run(["omarchy-shell", "island", "collapse"], check=True)
        print("Installed; backup:", backup)
        print(state.stdout.strip())
        break
else:
    shutil.copy2(backup / "shell.json", shell_config)
    if (backup / "clock-host").exists():
        shutil.copytree(backup / "clock-host", clock_host, dirs_exist_ok=True)
    else:
        shutil.rmtree(clock_host, ignore_errors=True)
    for name in files:
        if (backup / name).exists():
            shutil.copy2(backup / name, plugin / name)
        else:
            (plugin / name).unlink(missing_ok=True)
    shutil.copy2(backup / "looknfeel.lua", appearance)
    shutil.copy2(backup / "Notifications.qml", notification_service)
    subprocess.run(["hyprctl", "reload"], check=True)
    raise RuntimeError("Island did not reload; restored original files")
