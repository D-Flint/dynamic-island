# Dynamic Island file tree

```text
dynamic-island/
├── src/
│   ├── shell/          Shell entry, pill, hub, shared buttons and event models
│   ├── display/        Output arrangement, island placement, and pinned panels
│   ├── agents/         Agent UI, provider logos, status bridge and harnesses
│   ├── audio/          EasyEffects output preset picker and socket helper
│   ├── music/          Music UI, compact title, lyrics and audio levels
│   ├── notifications/ Notification state, history UI and daemon service
│   ├── timer/          Countdown state and compact and expanded controls
│   ├── hardware/       Keyboard RGB, Slash light, telemetry and fan controls
│   ├── settings/       Preferences state, settings panel, and shortcut setup
│   ├── bar-state/      Bar-widget visibility on the island's display
│   └── i18n/           Translation strings
├── clock-host/         Separate clock and calendar plugin
├── tests/
│   ├── unit/python/    Helper and install tests
│   ├── unit/node/      JavaScript model and harness tests
│   ├── agents/        Qt Quick provider and panel suites
│   ├── audio/         Qt Quick preset selection and reopen suite
│   ├── display/       Qt Quick arrangement and confirmation suite
│   ├── hardware/      Qt Quick client and lighting controls
│   ├── layout/        Qt Quick geometry and compositor fixtures
│   ├── music/         Qt Quick compact media and player suites
│   ├── notifications/ Qt Quick notification history suite
│   ├── settings/      Qt Quick preferences suite
│   ├── timer/         Qt Quick countdown suites
│   ├── *_runtime/     Isolated display, MPRIS and timer integration fixtures
│   └── live_*.py      Desktop feature checks
├── tools/              Install map, regression runner and desktop utilities
├── memory/             Current state, decisions, implementation and history
├── review-assets/      Captures and verification evidence
├── backups/            Local installation snapshots (gitignored)
├── .gitignore          Git ignore rules for backups and local caches
├── install.py          Desktop plugin installer
└── install_harnesses.py  Harness adapter installer
```

## Where to edit an element

| Element | Source | Relevant checks |
| --- | --- | --- |
| Compact pill, chip ordering, overflow, hover, and shared hub | [Osd.qml](src/shell/Osd.qml), [IslandModel.js](src/shell/IslandModel.js), [hub transitions](src/shell/HubTransitions.qml), [surface animation](src/shell/HubSurface.qml) | [Geometry suite](tests/layout/), [hub transitions](tests/layout/tst_hub_transitions.qml), [island model](tests/unit/node/test_island_model.mjs) |
| Shared button styling and text labels | [IslandButton.qml](src/shell/IslandButton.qml), [English strings](src/i18n/en.json) | Qt Quick suite for the affected panel |
| Expanded Music, progress, and playback buttons | [MusicView.qml](src/music/MusicView.qml), [MusicModel.js](src/music/MusicModel.js) | [Music suite](tests/music/), [MPRIS transport](tests/mpris_runtime/run.py) |
| Compact media title and lyrics | [CompactMediaTitle.qml](src/music/CompactMediaTitle.qml), [Lyrics.py](src/music/Lyrics.py), [compact bindings in Osd.qml](src/shell/Osd.qml) | [Compact media](tests/music/tst_compact_media.qml), [lyrics helper](tests/unit/python/test_lyrics.py) |
| Audio activity | [AudioLevels.py](src/music/AudioLevels.py), [audio bindings in Osd.qml](src/shell/Osd.qml) | [Audio helper](tests/unit/python/test_audio_levels.py), [live audio](tests/live_audio.py) |
| Audio tab and EasyEffects output presets | [AudioPresetView.qml](src/audio/AudioPresetView.qml), [EasyEffectsPresets.py](src/audio/EasyEffectsPresets.py), [hub navigation](src/shell/Osd.qml) | [Qt Quick picker](tests/audio/tst_audio_presets.qml), [isolated socket tests](tests/unit/python/test_easyeffects_presets.py) |
| Agents list, session details, and capacity | [AgentView.qml](src/agents/AgentView.qml), [IslandModel.js](src/shell/IslandModel.js), [Osd.qml](src/shell/Osd.qml) | [Agents suite](tests/agents/), [capacity model](tests/unit/node/test_agent_capacity.mjs) |
| Agent monitor startup, shutdown, and retry | [Osd.qml](src/shell/Osd.qml) | [Desktop lifecycle check](tests/live_agent_monitor.py) |
| Agent icons, ring, and provider status | [AgentIcon.qml](src/agents/AgentIcon.qml), [AgentProviderIcon.qml](src/agents/AgentProviderIcon.qml), [provider artwork](src/agents/agent-logos/), [AgentActivityRing.qml](src/agents/AgentActivityRing.qml), [status bridge and adapters](src/agents/), [Codex lifecycle follower](src/agents/CodexStatus.py), [Hermes runtime reader](src/agents/HermesStatus.py) | [Provider icons](tests/agents/tst_provider_motion.qml), [agent helper](tests/unit/python/test_agent_status.py), [Codex lifecycle](tests/unit/python/test_codex_status.py), [Hermes lifecycle](tests/unit/python/test_hermes_status.py), [harness tests](tests/unit/node/test_harnesses.mjs) |
| Notification bell, history, delivery, and DND | [NotificationState.qml](src/notifications/NotificationState.qml), [NotificationView.qml](src/notifications/NotificationView.qml), [daemon service](src/notifications/Notifications.qml) | [Notification suites](tests/notifications/), [isolated daemon and history reconciliation](tests/notifications_runtime/run.py), [live notifications](tests/live_notification.py), [live DND](tests/live_dnd.py) |
| Volume, brightness, and battery previews | [Osd.qml](src/shell/Osd.qml), [OsdModel.js](src/shell/OsdModel.js) | [OSD model](tests/unit/node/test_osd_model.mjs), [live OSD](tests/live_osd.py) |
| Timer chip, setup, countdown, and persistence | [TimerCompact.qml](src/timer/TimerCompact.qml), [TimerView.qml](src/timer/TimerView.qml), [TimerState.qml](src/timer/TimerState.qml) | [Timer suite](tests/timer/), [isolated runtime](tests/timer_runtime/) |
| Hardware tab, RGB, Slash light, telemetry, and fan curves | [HardwareView.qml](src/hardware/HardwareView.qml), [HardwareClient.qml](src/hardware/HardwareClient.qml), [KeyboardColorPicker.qml](src/hardware/KeyboardColorPicker.qml), [Hardware.py](src/hardware/Hardware.py), [hardware guide](HARDWARE.md) | [Qt hardware client](tests/hardware/tst_hardware_client.qml), [Qt lighting suite](tests/hardware/), [hardware helper](tests/unit/python/test_hardware.py), [desktop hardware check](tests/live_hardware.py) |
| GA403UV keyboard brightness keys | [hwdb mapping](src/hardware/90-island-ga403uv-keyboard.hwdb), [Hyprland bindings](HARDWARE.md) | [Hardware tests](tests/unit/python/test_hardware.py) |
| Settings, preferences state, and show/hide shortcut | [IslandPreferences.qml](src/settings/IslandPreferences.qml), [SettingsView.qml](src/settings/SettingsView.qml), [ConfigureShortcut.py](src/settings/ConfigureShortcut.py) | [Preferences suite](tests/settings/tst_preferences.qml), [Settings suite](tests/settings/tst_settings.qml), [shortcut helper](tests/unit/python/test_shortcut.py) |
| Displays tab, Lua rule capture, persisted layout and recovery | [DisplayView.qml](src/display/DisplayView.qml), [DisplayClient.qml](src/display/DisplayClient.qml), [DisplayArrangement.js](src/display/DisplayArrangement.js), [DisplayController.py](src/display/DisplayController.py), [DisplayRules.lua](src/display/DisplayRules.lua), [installer hook](tools/display_install.py) | [Qt Quick arrangement](tests/display/), [controller unit tests](tests/unit/python/test_display_controller.py), [nested Hyprland recovery](tests/display_runtime/controller.py) |
| Island placement and pinned Music or Agents | [IslandPreferences.qml](src/settings/IslandPreferences.qml), [DisplayWindow.qml](src/display/DisplayWindow.qml), [PinnedPanel.qml](src/display/PinnedPanel.qml) | [Preferences suite](tests/settings/tst_preferences.qml), [display runtime](tests/display_runtime/run.py), [pin geometry](tests/live_pin_geometry.py) |
| Clock, calendar, Globe, Weather, and bar visibility | [Clock host](clock-host/), [bar state](src/bar-state/), [installer](install.py) | [Clock model](tests/unit/node/test_clock_model.mjs), [calendar](tests/live_calendar.py), [bar visibility](tests/live_bar_visibility.py) |

The [install mapping](tools/layout.py) connects these editable paths to the flat island plugin used by Omarchy. [Project memory](memory/README.md) links design constraints, current work, historical changes, and verification details.
