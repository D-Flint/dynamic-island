"""Map feature sources to the existing Omarchy plugin installation paths.

Shared by the installer, offline QML test staging, and preview capture tools.
"""

from pathlib import Path
import shutil


# Repository root and top-level source/asset locations used across installer and tools.
ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "src"
AGENTS_SOURCE = SOURCE / "agents"
CLOCK_HOST = ROOT / "clock-host"
GLASS_RULE = SOURCE / "shell/glass.lua"
NOTIFICATION_SERVICE = SOURCE / "notifications/Notifications.qml"

# Map installed plugin-relative paths to editable files under src/ across all features.
# QML resolves sibling components, scripts and assets within the installed plugin.
# Keep its relative paths stable even when the editable source moves.
PLUGIN_FILES = {
    "IslandModel.js": SOURCE / "shell/IslandModel.js",
    "OsdModel.js": SOURCE / "shell/OsdModel.js",
    "HubSurface.qml": SOURCE / "shell/HubSurface.qml",
    "HubTransitions.qml": SOURCE / "shell/HubTransitions.qml",  # Shared hub lifetime and hover timers.
    "IslandButton.qml": SOURCE / "shell/IslandButton.qml",
    # The hook may load before any Quickshell window exists.
    "DisplayRules.lua": SOURCE / "display/DisplayRules.lua",
    "DisplayController.py": SOURCE / "display/DisplayController.py",
    "DisplayClient.qml": SOURCE / "display/DisplayClient.qml",
    "DisplayView.qml": SOURCE / "display/DisplayView.qml",
    "DisplayArrangement.js": SOURCE / "display/DisplayArrangement.js",
    "DisplayWindow.qml": SOURCE / "display/DisplayWindow.qml",
    "PinnedPanel.qml": SOURCE / "display/PinnedPanel.qml",
    "AgentView.qml": AGENTS_SOURCE / "AgentView.qml",
    "AgentIcon.qml": AGENTS_SOURCE / "AgentIcon.qml",
    "AgentProviderIcon.qml": AGENTS_SOURCE / "AgentProviderIcon.qml",
    "AgentActivityRing.qml": AGENTS_SOURCE / "AgentActivityRing.qml",
    "AgentStatus.py": AGENTS_SOURCE / "AgentStatus.py",
    "CodexStatus.py": AGENTS_SOURCE / "CodexStatus.py",
    "HermesStatus.py": AGENTS_SOURCE / "HermesStatus.py",  # Native runtime reader for the agent follower.
    "codex-session.json": AGENTS_SOURCE / "codex-session.json",
    "agent-logos/agent.svg": AGENTS_SOURCE / "agent-logos/agent.svg",
    "agent-logos/agy.svg": AGENTS_SOURCE / "agent-logos/agy.svg",
    "agent-logos/claude.svg": AGENTS_SOURCE / "agent-logos/claude.svg",
    "agent-logos/codex.svg": AGENTS_SOURCE / "agent-logos/codex.svg",
    # Keep the upstream Hermes attribution in the installed bundle with the mark.
    "agent-logos/hermes.png": AGENTS_SOURCE / "agent-logos/hermes.png",
    "agent-logos/hermes-LICENSE.txt": AGENTS_SOURCE / "agent-logos/hermes-LICENSE.txt",
    "agent-logos/opencode.svg": AGENTS_SOURCE / "agent-logos/opencode.svg",
    "MusicView.qml": SOURCE / "music/MusicView.qml",
    "CompactMediaTitle.qml": SOURCE / "music/CompactMediaTitle.qml",
    "MusicModel.js": SOURCE / "music/MusicModel.js",
    "Lyrics.py": SOURCE / "music/Lyrics.py",
    "AudioLevels.py": SOURCE / "music/AudioLevels.py",
    "AudioPresetView.qml": SOURCE / "audio/AudioPresetView.qml",
    "EasyEffectsPresets.py": SOURCE / "audio/EasyEffectsPresets.py",
    "NotificationState.qml": SOURCE / "notifications/NotificationState.qml",
    "NotificationView.qml": SOURCE / "notifications/NotificationView.qml",
    "TimerState.qml": SOURCE / "timer/TimerState.qml",
    "TimerCompact.qml": SOURCE / "timer/TimerCompact.qml",
    "TimerView.qml": SOURCE / "timer/TimerView.qml",
    "Hardware.py": SOURCE / "hardware/Hardware.py",
    "HardwareClient.qml": SOURCE / "hardware/HardwareClient.qml",
    "HardwareView.qml": SOURCE / "hardware/HardwareView.qml",
    "KeyboardColorPicker.qml": SOURCE / "hardware/KeyboardColorPicker.qml",
    "SettingsView.qml": SOURCE / "settings/SettingsView.qml",
    "IslandPreferences.qml": SOURCE / "settings/IslandPreferences.qml",
    "ConfigureShortcut.py": SOURCE / "settings/ConfigureShortcut.py",
    "bar-state/qmldir": SOURCE / "bar-state/qmldir",
    "bar-state/IslandBarState.qml": SOURCE / "bar-state/IslandBarState.qml",
    "bar-state/HideOnIslandScreen.qml": SOURCE / "bar-state/HideOnIslandScreen.qml",
    "i18n/en.json": SOURCE / "i18n/en.json",
    "Osd.qml": SOURCE / "shell/Osd.qml",
}


def copy_plugin(destination, *, include_helpers=True):
    """Assemble the plugin without accessing user configuration or state."""
    for name, source in PLUGIN_FILES.items():
        # QML fixtures can replace or omit helpers that use real desktop state.
        if not include_helpers and source.suffix == ".py":
            continue
        target = destination / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, target)
