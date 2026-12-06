# Dynamic Island changelog

## 2026-12-06 — Rewrite the project README

Replaced the revision-by-revision feature notes in [README.md](../README.md) with a current overview, concise installation guidance, feature and data-use summaries, optional integration details, and development pointers. Added the existing compact-pill capture and linked the current project documentation.

Verified the README's local Markdown links and image target against files in the repository. Documentation-only change; the installed plugin and desktop state were not changed.

## 2026-12-05 — Support Hyprland 0.57 Lua bind dispatchers and Omarchy 4.6 clock resync

Updated Dynamic Island's shortcut manager and clock-host plugin for Omarchy 4.6.0-1 (Hyprland 0.57.2):

- **Shortcut dispatcher matching ([ConfigureShortcut.py](../src/settings/ConfigureShortcut.py), [test_shortcut.py](../tests/unit/python/test_shortcut.py), [live_shortcut.py](../tests/live_shortcut.py))**: Added `LUA_DISPATCHERS = frozenset({"__lua", "HL.Dispatcher(exec_cmd)"})` so Hyprland 0.57.2's renamed Lua exec dispatcher is recognized as the island's own binding instead of triggering a false collision error, updated `live_shortcut.py` to match both dispatcher strings, and expanded `test_own_lua_binding_is_not_a_collision` to cover both dispatchers and reject unrelated dispatchers such as `HL.Dispatcher(focus)`.
- **Clock wake-from-sleep resync ([WallClock.qml](../clock-host/WallClock.qml), [Panel.qml](../clock-host/Panel.qml), [BarWidget.qml](../clock-host/BarWidget.qml))**: Added `resync()` to `WallClock.qml`, `Panel.qml`, and `BarWidget.qml` plus the `resync` method on `ShellIpc` (`target: "omarchy.clock"`) so Omarchy 4.6's `omarchy-clock-resync.service` updates the bar and calendar clocks after suspend without resetting a browsed calendar month.

Verified offline (`python tools/check.py python`: 111 passed; `python tools/check.py node`: 13 passed; `python tools/check.py qml`: all 9 suites passed — 22 agents, 16 audio, 9 display, 28 hardware, 26 layout, 35 music, 25 notifications, 15 settings, 13 timer) and deployed live with `python3 install.py --restart-shell` (backup `backups/20261205-130017/`, `uiRevision: 44`, which also refreshed the `d-flint.island-weather` and `d-flint.island-elsewhen` wrappers from Omarchy 4.6). Verified live: `ConfigureShortcut.py "SUPER + ALT + I"` (`{"ok": true, "shortcut": "SUPER + ALT + I", "message": "Shortcut saved."}`), `omarchy-shell island keyboard` IPC toggle, `omarchy-shell omarchy.clock resync`, `systemctl --user start omarchy-clock-resync.service`, `tests/live_calendar.py`, `tests/live_smoke.py`, and `tests/live_bar_visibility.py`. Note: `tests/live_shortcut.py` timed out because `wtype` virtual-keyboard events did not trigger Hyprland 0.57.2's compositor bind, so physical `SUPER + ALT + I` confirmation remains for the user.

## 2026-12-05 — Remap GA403UV brightness-down key from F23 to F19

Updated the ASUS ROG Zephyrus G14 (GA403UV) keyboard-brightness-down scancode remap (`0xff3100c5`) from `f23` to `f19` so Linux's XKB `inet` map no longer translates it to `XF86TouchpadOff` (which triggered Omarchy's "Disable touchpad" binding):

- **Source & docs ([90-island-ga403uv-keyboard.hwdb](../src/hardware/90-island-ga403uv-keyboard.hwdb), [HARDWARE.md](../HARDWARE.md))**: Changed `KEYBOARD_KEY_ff3100c5` from `f23` to `f19` while keeping `KEYBOARD_KEY_ff3100c4=f24`, and updated the documented Hyprland binding from `F23` to `F19`.
- **Live config & hwdb deployment**: Backed up `~/.config/hypr/bindings.lua` to `~/.config/hypr/bindings.lua.bak.1796443030`, updated the brightness-down binding in `~/.config/hypr/bindings.lua` from `F23` to `F19` (leaving `F24` and Omarchy's default `XF86TouchpadToggle` binding untouched), installed the updated hwdb file to `/etc/udev/hwdb.d/90-island-ga403uv-keyboard.hwdb`, rebuilt with `systemd-hwdb update`, retriggered udev on `0b05:19b6`, and reloaded Hyprland (`hyprctl reload`).

Verified with `hyprctl configerrors` (empty), `hyprctl binds` (`F19` for Keyboard brightness down, `F24` for Keyboard brightness up, `XF86TouchpadToggle` present, no `F23`), `diff -u` between source and `/etc/udev/hwdb.d/90-island-ga403uv-keyboard.hwdb` (identical), `udevadm info -q property -n /dev/input/laptop-kbd` (`KEYBOARD_KEY_ff3100c5=f19`, `KEYBOARD_KEY_ff3100c4=f24`), offline `python tools/check.py python test_hardware test_install_manifest` (26 passed), and live `Hardware.py keyboard-brightness up` / `down` (`0%` → `10%` → `0%`, Static RGB `[136, 136, 136]` restored). Did not reinstall the island plugin or restart the shell because no files in [layout.py](../tools/layout.py) changed. Physical `Fn+F2`, `Fn+F3`, and `Fn+F10` presses remain to be confirmed by the user on the laptop.

## 2026-12-02 — Add block-level comments and docstrings across Dynamic Island codebase

Added purposeful top-of-file descriptions, Python module/function/class docstrings, and block-level comments explaining what each code block does and why it exists across all 145 active source, clock-host, installer, tooling, unit-test, Qt Quick test, runtime-fixture, and live-check files in `dynamic-island/` (leaving archived baselines under `review-assets/` untouched):

- **Source & clock-host (51 files)**: Documented all modules across [src/shell/](../src/shell/), [src/bar-state/](../src/bar-state/), [src/agents/](../src/agents/), [src/audio/](../src/audio/), [src/music/](../src/music/), [src/timer/](../src/timer/), [src/display/](../src/display/), [src/settings/](../src/settings/), [src/hardware/](../src/hardware/), [src/notifications/](../src/notifications/), and [clock-host/](../clock-host/), preserving all existing upstream comments and runtime-patched strings.
- **Installers & tools (16 files)**: Documented [install.py](../install.py), [install_harnesses.py](../install_harnesses.py), and all manifest, verification, check, and preview-capture scripts under [tools/](../tools/).
- **Tests & fixtures (78 files)**: Documented all Python and Node unit tests under [tests/unit/](../tests/unit/) and [notification_policy.mjs](../tests/notification_policy.mjs), all 9 Qt Quick test suites and mock QML/C helpers under [tests/](../tests/), all isolated runtime fixtures (`display_runtime`, `mpris_runtime`, `notifications_runtime`, `timer_runtime`, `compact_runtime.py`), and all 19 desktop checks (`tests/live_*.py`).

Verified with zero non-comment changes: executable token-equivalence audit against `HEAD` across all 145 active files (0 files with executable token diffs, 0 files with zero comments, 0 files >50 lines under 3% comment density, and `review-assets/` untouched), `python3 -m py_compile` on all 65 Python files, `node --check` on all 14 `.mjs` files, `luac -p` on both Lua files, `python tools/check.py python` (111 passed), `python tools/check.py node` (13 passed), and `python tools/check.py qml` (all 9 suites passed: 22 agents, 16 audio, 9 display, 28 hardware, 26 layout, 35 music, 25 notifications, 15 settings, 13 timer). Not reinstalled on the live desktop because executable behavior is unchanged.

## 2026-12-02 — Deepen HubTransitions to own canonical view routing and close protection

Consolidated hub lifetime, canonical active view routing, latched hover occupancy, and close-protection enforcement into [HubTransitions.qml](../src/shell/HubTransitions.qml) and removed overlapping view/hover state from [Osd.qml](../src/shell/Osd.qml):

- **Deep hub transitions ([HubTransitions.qml](../src/shell/HubTransitions.qml))**: Kept the four distinct modes (`Closed`, `Preview`, `FocusedPreview`, `Explicit`) behind a private `QtObject` state store and added read-only `activeView` (`""` while closed, otherwise one of `validViews`), `lastActivityCategory`, and `hovered`, along with `openPreview(view)`, `openView(view, keepPreview, rememberCategory)`, `isValidView(view)`, `isCategoryView(view)`, and a pre-collapse `closing()` signal. Enforced `closeProtected` directly inside `close()` (returning `false` when protected and `true` when closed) and cleared `hovered` in `outputChanged()`, `close()`, and `exitTimer.onTriggered`.
- **Shell cleanup ([Osd.qml](../src/shell/Osd.qml))**: Removed mutable `timerSetupOpen`, `notificationCenterOpen`, `displayChooserOpen`, `overflowOpen`, `activeTab`, `expandedCategory`, `hovered`, `clusterHovered`, and `focusHub`, deriving read-only compatibility properties from `hubTransitions` for `ShellIpc.state()` and child panels. Replaced manual cross-flag clearing in `openTimerSetup`, `openOverflow`, `bell`, `openCategory`, `selectTab`, `previewCategory`, and `close()` with `HubTransitions` intent calls while keeping hit geometry, `HubSurface` morph animations, `panelScroll`, and Wayland/Qt focus ownership (`focusGrab`, `WlrLayershell.keyboardFocus`) in `Osd.qml`.
- **Tests ([tst_hub_transitions.qml](../tests/layout/tst_hub_transitions.qml))**: Migrated existing transition tests to `openPreview`/`openView`/`close` and added `test_cross_view_transitions_keep_single_active_view`, `test_header_navigation_across_views_preserves_preview_dismissal`, `test_close_enforces_close_protected_internally`, and `test_output_change_cancels_pending_and_active_previews_unless_protected`.

Verified offline with `/usr/lib/qt6/bin/qmllint src/shell/HubTransitions.qml` (exited `0`), `python tools/check.py qml layout` (26 passed: 12 `HubTransitions` + 14 `SharedSurface`), `python tools/check.py qml` (all 9 suites passed: 22 agents, 16 audio, 9 display, 28 hardware, 26 layout, 35 music, 25 notifications, 15 settings, 13 timer), `python tools/check.py node` (13 passed), `python tools/check.py python` (111 passed), and `python tests/layout/compact_runtime.py` (`PASS: compact resizing, expanded clock fit, and fixed 440px width in both appearances`). Installed live with `python install.py` (backup `backups/20261202-105320/`) and `omarchy restart shell`, and verified `omarchy-shell island state` (`uiRevision: 44`), `python tests/live_input.py --report /tmp/island-input-verification.json` (both `island` and `notch` hover/header/click-through, explicit open survival, and output relocation passed), and `python tests/live_smoke.py` (passed, leaving island collapsed).

## 2026-12-02 — Deepen CodexStatus.py into CodexFollower and inject providers into AgentFollower

Refactored Codex session tracking into a self-contained `CodexFollower` provider matching `HermesFollower`'s `snapshots(now, limit)` interface and injected provider followers into `AgentFollower`:

- **Deep Codex follower ([CodexStatus.py](../src/agents/CodexStatus.py))**: Added `CodexFollower(binding, proc_root=Path("/proc"), home=None)` owning bound-session reading/validation (`_read_binding`, `_plain`, `_valid_session_id`), exact-inode liveness, live rollout discovery, `session_meta` header verification, regular-subagent idle suppression and `guardian` filtering, bound-vs-live deduplication, and full normalized rate-limit schema emission (`window`, `source`, `usedPercent`, `remainingPercent`, `remainingAllowance`, `resetAt`, optional `observedAt`) inside `SessionFollower.apply`. Preserved the single shared `/proc` traversal in `scan_codex_sessions(..., home=None)` across bound inode checks and live discovery (including malformed/missing binding fallback). Removed shallow wrappers (`codex_open_logs`, `session_is_open`) and the unused standalone `main()` CLI after confirming zero callers across `src/`, `tools/`, and `tests/`.
- **Provider-agnostic aggregator ([AgentStatus.py](../src/agents/AgentStatus.py))**: Updated `AgentFollower.__init__(directory, binding, selection, *, providers=None)` to default to `(HermesFollower(), CodexFollower(binding))` while accepting injected provider instances; removed `codex_snapshot`, `_read_codex`, and the inline `live_codex` JSONL `session_meta`/`guardian` loop so `AgentFollower` owns only bridge records, provider aggregation, session deduplication, observed timeline tracking, and selection policy with the `follow --snapshots` JSON schema unchanged.
- **Tests & locator ([test_codex_status.py](../tests/unit/python/test_codex_status.py), [test_agent_status.py](../tests/unit/python/test_agent_status.py), [test_hermes_status.py](../tests/unit/python/test_hermes_status.py), [FILE_TREE.md](../FILE_TREE.md))**: Replaced `codex_open_logs`/`session_is_open` tests in `test_codex_status.py` with direct `CodexFollower.snapshots(...)` tests over synthetic `/proc` trees and temp directories (single `/proc` walk, bound inode replacement, malformed binding fallback, `guardian`/subagent filtering, closed/reopened transitions, deduplication, `limit`, and rate-limit schema); migrated `test_agent_status.py` and `test_hermes_status.py` to inject temp-dir-backed `CodexFollower` and `HermesFollower` instances instead of monkey-patching `AgentStatus.scan_codex_sessions`, `HERMES_HOME`, or `self.follower.hermes`; linked `CodexStatus.py` and `test_codex_status.py` in `FILE_TREE.md`.

Verified offline with `python tools/check.py python test_codex_status test_agent_status test_hermes_status` (43 passed), `python tools/check.py python` (111 passed), and `python tools/check.py node test_harnesses.mjs` (4 passed). Installed on the live desktop with `python install.py` (backup `backups/20261202-104031/`) followed by `omarchy restart shell`, and verified `omarchy-shell island state` (`uiRevision: 44`), live `AgentStatus.py follow --snapshots` daemon (`PID 207377`), and `python3 ~/.config/omarchy/plugins/d-flint.osd/AgentStatus.py follow --once --snapshots` output schema and live/bound Codex rows.

## 2026-12-02 — Consolidate island preferences into IslandPreferences.qml

Collapsed the three-way split of `~/.local/state/omarchy/island.json` parsing, validation, clamping, persistence, screen resolution, and shortcut updates into one deep module at [IslandPreferences.qml](../src/settings/IslandPreferences.qml) and deleted shallow `src/display/DisplayModel.js`:

- **Deep preferences module ([IslandPreferences.qml](../src/settings/IslandPreferences.qml))**: Owns `FileView` load/watch/atomic-save, `ready` gating (assigning all validated fields before flipping `ready = true`), unknown-key preservation across saves and external reloads, unified schema validation and `[320..700]` `compactWidth` clamping (`style`, `display`, `islandEnabled`, `lyricsVisible`, `placement`, `preferredCategory`, `categoryOrder`, `userOrdered`, `reduceMotion`, `compactWidthLimit`, `shortcut`, `pinnedPanels`), screen resolution (`selectedScreen`, `displayMissing`, `displayLabel`, `displayOptions`) driven by `connectedScreens` and `focusedMonitorName` with disconnected-display preservation, [ConfigureShortcut.py](../src/settings/ConfigureShortcut.py) process orchestration (`shortcutUpdating`, `shortcutResult`, `setShortcut` blocking `"off"` when disabled), and semantic mutators (`setStyle`, `setDisplay`, `setLyricsVisible`, `setIslandEnabled`, `updateLayout`, `reorderCategory`, `updatePinnedPanel`, `panelSettings`).
- **Model, callers, and manifest cleanup ([IslandModel.js](../src/shell/IslandModel.js), [Osd.qml](../src/shell/Osd.qml), [SettingsView.qml](../src/settings/SettingsView.qml), [MusicView.qml](../src/music/MusicView.qml), [PinnedPanel.qml](../src/display/PinnedPanel.qml), [layout.py](../tools/layout.py), [FILE_TREE.md](../FILE_TREE.md), [README.md](../README.md))**: Deleted `src/display/DisplayModel.js`; removed `layoutPreferences` and `reorderCategory` from `IslandModel.js` while keeping `clusterActivities` self-contained; migrated `Osd.qml`, `SettingsView.qml`, `MusicView.qml`, and `PinnedPanel.qml` to read and mutate through `IslandPreferences` with all `ShellIpc` commands and `state()` payload fields preserved; updated `tools/layout.py`, `FILE_TREE.md`, `README.md`, and runtime fixtures (`tests/display_runtime/run.py`, `tests/notifications_runtime/run.py`, `tests/layout/compact_runtime.py`, `tests/live_agent_idle.py`).
- **Offline and runtime tests ([tst_preferences.qml](../tests/settings/tst_preferences.qml), [tst_settings.qml](../tests/settings/tst_settings.qml), [tst_music.qml](../tests/music/tst_music.qml), [test_island_model.mjs](../tests/unit/node/test_island_model.mjs), [check.py](../tools/check.py))**: Extended `tests/timer/imports/Quickshell/Io/` (`FileView`, `Process`, `StdioCollector`) for the `settings` suite; added 7 `IslandPreferences` test functions covering malformed JSON, unknown-key preservation, `compactWidth` clamping, `ready` gating and disabled startup, display disconnect/reconnect fallback, category reordering, pinned panels, and shortcut updates; replaced the 53-line fake `preferences` stub in `tst_settings.qml` with a real `IslandPreferences` instance; updated `tst_music.qml` to use `hub.preferences.setLyricsVisible`; deleted redundant `tests/unit/node/test_display.mjs` and the `layoutPreferences`/`reorderCategory` checks in `test_island_model.mjs`.

Verified offline with `/usr/lib/qt6/bin/qmllint` on `src/settings/IslandPreferences.qml`, `src/shell/Osd.qml`, `src/settings/SettingsView.qml`, `src/music/MusicView.qml`, and `src/display/PinnedPanel.qml` (exited `0`, pre-existing unresolved `qs.Commons`/`Quickshell` and `unqualified`/`missing-property` warnings), `python tools/check.py python` (109 passed), `python tools/check.py node` (13 passed), `python tools/check.py qml` (all 9 suites passed: 22 agents, 16 audio, 9 display, 28 hardware, 22 layout, 35 music, 25 notifications, 15 settings [9 `IslandPreferences` + 6 `IslandSettings` including setup/teardown], 13 timer), `python tests/display_runtime/run.py` (`PASS: disconnect/reconnect cycle 1... cycle 2... late compositor close... hidden windows stay hidden...`), and `python tests/notifications_runtime/run.py` (`PRIVATE_NOTIFICATION_PASS`). Installed on the live desktop with `python install.py` (backup `backups/20261202-100918/`) followed by `omarchy restart shell`, and verified `omarchy-shell island state` returned `uiRevision: 44` with all preference fields intact.

## 2026-12-02 — Extract HardwareClient from HardwareView

Extracted all [Hardware.py](../src/hardware/Hardware.py) process orchestration, 80 ms keyboard RGB throttle queueing, Static-vs-animated brightness translation, partial snapshot merging, telemetry polling demand, and unified transient action-receipt state out of [HardwareView.qml](../src/hardware/HardwareView.qml) into [HardwareClient.qml](../src/hardware/HardwareClient.qml) (335 lines), matching the `DisplayClient.qml` / `DisplayView.qml` split:

- **Deep hardware client ([HardwareClient.qml](../src/hardware/HardwareClient.qml))**: Owns both `Process` lifecycles (`request` and `hardware.telemetryRequest`), telemetry polling (`hardware.telemetryTimer` gated on `active && ready && telemetryDemand`), `queueKeyboard`/`flushKeyboard` 80 ms throttle queue, Static percentage ↔ native 0–3 brightness rules, partial snapshot merging (`rgb` updates keyboard fields and clears stale `brightnessPercent` without touching Slash/fans/telemetry; `slash` updates only `slash`; `telemetry` updates only `cpuTemp`/`rpm`; `status` refreshes all sections), and a single `confirmTimer` + `submitState(key)` / `clearConfirmation()` / `clearTransient()` state machine replacing the five separate confirmation timers and duplicated reset blocks.
- **View & manifest cleanup ([HardwareView.qml](../src/hardware/HardwareView.qml), [layout.py](../tools/layout.py), [FILE_TREE.md](../FILE_TREE.md))**: Reduced `HardwareView.qml` from 1,164 to 982 lines focused on presentation, curve/color drafts, focus, and disclosures; hosts a dormant default `HardwareClient` while accepting an injected `client` seam; preserves `HardwareView.navigationTargets()` shape for `Osd.qml` and `tests/live_hardware.py`; registered `HardwareClient.qml` in `tools/layout.py` and `FILE_TREE.md`.
- **Offline tests ([tst_hardware_client.qml](../tests/hardware/tst_hardware_client.qml), [tst_keyboard_color.qml](../tests/hardware/tst_keyboard_color.qml))**: Added 6 `HardwareClient` unit test cases (8 test functions including setup/teardown) covering initial status & reopen lifecycle, 80 ms RGB throttling & retry, Static ↔ animated brightness transitions, partial snapshot merging, unified receipt lifecycle & cancellation, and telemetry demand gating. Refactored `tst_keyboard_color.qml` (20 test functions) to inject a `FakeHardwareClient` seam instead of mutating internal `Process` children directly.

Verified offline with `/usr/lib/qt6/bin/qmllint` on `src/hardware/HardwareClient.qml` and `src/hardware/HardwareView.qml` (exited `0`, pre-existing unresolved `qs.Commons`/`Quickshell` and `block-scope-var-declaration`/`unqualified` warnings), `python tools/check.py qml hardware` (28 passed: 8 `HardwareClient` + 20 `KeyboardColor`), `python tools/check.py qml` (all 9 suites passed: 22 agents, 16 audio, 9 display, 28 hardware, 22 layout, 35 music, 25 notifications, 6 settings, 13 timer), and `python tools/check.py python` (109 passed, including 2 `test_install_manifest`). Installed on the live desktop with `python install.py --restart-shell` (backup `backups/20261202-092604/`), confirmed `omarchy-shell island state` `hardware` payload shape, and verified end-to-end on ASUS GA403UV hardware with `python tests/live_hardware.py` (`rgbUpdatesWhileDragging`, `rapidDragKeepsLatestValue`, `rgbApplyPreservesFanDraft`, `rgbFieldsApplyAutomatically`, `rgbDoesNotChangeFans`, `brightnessAppliesAutomatically`, `fanApplyPreservesLiveRgb`, `fanDraftAndExactPersistence`, `fanProfileAndKeyboardIsolation`, `customEnableAndBiosRestore`, `allThreeFanEditors`, `bothAppearances`, `originalHardwareRestored` all `true`; regenerated PNG captures under `review-assets/` were discarded to keep the commit scoped).

## 2026-12-01 — Consolidate notification state into NotificationState.qml

Consolidated all Dynamic Island notification queue state, 4-second live grouping, priority preemption, duplicate live-presentation suppression, agent-detail suppression, transient preview pause/resume, 24-hour expiry scheduling, read-state persistence, and daemon history reconciliation into one deep module at [NotificationState.qml](../src/notifications/NotificationState.qml):

- **Deep notification state module ([NotificationState.qml](../src/notifications/NotificationState.qml))**: Owns the 40-item / 24-hour `queue`, `unreadCount`, `urgentCount`, `activeNotice`, `filter`, `quiet`, `transientActive`, `transientKey`, `readStateReady`, `persistentRequested` signal, internal pure normalization/reconciliation helpers, read-state `FileView` (`~/.local/state/omarchy/island-notification-read.json`) with startup load/dirty race protection, startup retry and 24-hour expiry timers, an IPC adapter seam (`islandHistory`, `openFromIsland`), a `clockNow` hook, and single-call intents (`ingest`, `syncHistory`, `acknowledgeOrMarkRead`, `markRead`, `markAllRead`, `open`, `dismissActive`, `pauseTransient`, `resumeTransient`).
- **Model, view, and shell cleanup ([IslandModel.js](../src/shell/IslandModel.js), [NotificationView.qml](../src/notifications/NotificationView.qml), [Osd.qml](../src/shell/Osd.qml))**: Removed the migrated notification helpers and unused `groupNotifications` from `IslandModel.js`; updated `NotificationView.qml` to consume `hub.notificationState` and call `acknowledgeOrMarkRead(key)` directly; replaced the imperative notification orchestration in `Osd.qml` with `NotificationState` while preserving all `ShellIpc` targets and hover/expand pause-resume behavior.
- **Install map, file tree, and runtime fixtures ([layout.py](../tools/layout.py), [FILE_TREE.md](../FILE_TREE.md), [check.py](../tools/check.py), [notifications_runtime/run.py](../tests/notifications_runtime/run.py), [compact_runtime.py](../tests/layout/compact_runtime.py), [live_agent_idle.py](../tests/live_agent_idle.py))**: Registered `NotificationState.qml` in the plugin layout and file tree, added `tests/timer/imports` to the `notifications` QML test runner imports, and updated isolated runtime/preview scripts to redirect `NotificationState.qml` state paths and observe `island.notificationState`.
- **Offline and view tests ([tst_notification_state.qml](../tests/notifications/tst_notification_state.qml), [tst_notification_view.qml](../tests/notifications/tst_notification_view.qml), [test_island_model.mjs](../tests/unit/node/test_island_model.mjs))**: Added 10 offline `NotificationState` tests covering queue bounds, 4-second grouping, reconciliation, startup read-state load/dirty race, priority preemption, duplicate live suppression, agent-detail suppression, pause/resume, and 24-hour expiry; replaced the fake `hub` in `tst_notification_view.qml` with a real `NotificationState` instance per test; removed redundant `tests/unit/node/test_notification_queue.mjs` and the notification checks from `test_island_model.mjs`.

Verified offline with `python tools/check.py python` (109 passed), `python tools/check.py node` (14 passed), and `python tools/check.py qml` (all 9 suites passed: 22 agents, 16 audio, 9 display, 19 hardware, 22 layout, 35 music, 25 notifications [12 `NotificationState` + 13 `NotificationView`], 6 settings, 13 timer). Verified end-to-end daemon reconciliation with `python tests/notifications_runtime/run.py` (`PRIVATE_NOTIFICATION_PASS`). Installed on the live desktop with `python install.py --restart-shell` (backup `backups/20261201-132150/`) and verified `omarchy-shell island state` plus `python tests/live_notification.py` and `python tests/live_dnd.py` (all passed).

## 2026-12-01 — Prepare dynamic-island for GitHub and fresh Omarchy installs

Updated [install.py](../install.py), repository tracking, documentation, and tests so Dynamic Island installs cleanly on stock Omarchy + Hyprland desktops as well as existing setups:

- **Fresh Omarchy plugin bootstrap & rollback ([install.py](../install.py))**: Refactored the installer into `install_island(...)` / `main()` with `load_builtin_catalog(...)`, `bootstrap_plugin(...)`, and `activate_cloned_plugins(...)`. When `d-flint.osd` or `d-flint.notifications` (or `Service.qml`) does not exist yet, `install_island` resolves `omarchy.osd` and `omarchy.notifications` via `omarchy-plugin-catalog` before modifying disk, clones them with `omarchy.clonedFrom` (setting `keepLoaded: true` and `entryPoints.panel: "Osd.qml"` on `d-flint.osd`), ensures `version: 1` and plugin activation (`plugins`, `disabledPlugins`, `cloneSourceRestores`) in `~/.config/omarchy/shell.json` (seeding from Omarchy's default `shell.json` if absent), reloads `omarchy-shell` config and rescans plugins, guards backups against missing files, and removes newly bootstrapped plugin directories (and newly created `shell.json`) on rollback while preserving pre-existing plugins and custom manifests on re-installs.
- **GitHub readiness ([.gitignore](../.gitignore), [FILE_TREE.md](../FILE_TREE.md))**: Added `.gitignore` to exclude `backups/`, `__pycache__/`, `*.py[cod]`, and temporary/editor files; untracked previously committed `backups/` and `__pycache__/` files from Git index (`git rm -r --cached`) without deleting local snapshots on disk.
- **Documentation ([README.md](../README.md#installation-omarchy))**: Added an **Installation (Omarchy)** section covering Omarchy + Hyprland prerequisites, optional feature dependencies (EasyEffects, GA403UV/ASUS hardware support, and `python install_harnesses.py`), clone/install commands, and backup-based uninstall/restore instructions.
- **Tests ([test_install.py](../tests/unit/python/test_install.py))**: Added 6 synthetic `unittest` cases in isolated temporary directories with mocked `omarchy-plugin-catalog` / `hyprctl` / `omarchy-shell` calls covering fresh-install bootstrap, missing `shell.json` seeding and cleanup, reload-timeout rollback, Hyprland `configerrors` rollback, idempotent existing-install updates/rollbacks, and missing catalog entry abort.

Verified with `python tools/check.py python` (109 passed), `python tools/check.py node` (15 passed), and `python tools/check.py qml` (all 9 suites passed: 22 agents, 16 audio, 9 display, 19 hardware, 22 layout, 35 music, 13 notifications, 6 settings, 13 timer). Installed live with `python install.py --restart-shell` (backup `backups/20261201-114558/`, ignored by `.gitignore`) and confirmed `omarchy-shell island state` settled at `uiRevision: 44`, `expanded: False`, `morph: 0`. Verified `git ls-files dynamic-island/backups/ dynamic-island/__pycache__/` returned 0 tracked files.

## 2026-12-01 — Remove obsolete animation plan directories

Removed the untracked `animation-plans/` directory (8 `.md` files) and the tracked `plans/` directory (12 `.md` files), and removed the stale directory references from [FILE_TREE.md](../FILE_TREE.md) and [IMPLEMENTATION.md](IMPLEMENTATION.md). Repository-only cleanup; deployed plugin payload unchanged.

## 2026-12-01 — Reduce lyric preload time to 300 ms

Reduced the lyric lead/preload offset in [`lyricAt`](../src/music/MusicModel.js) from `0.35` s (350 ms) to `0.30` s (300 ms) and updated the corresponding boundary assertions in [`test_music_model.mjs`](../tests/unit/node/test_music_model.mjs).

Verified with `python tools/check.py node` (15 passed) and `python tools/check.py qml music` (35 passed). Installed with `python install.py --restart-shell` (backup `backups/20261201-102804/`) and confirmed the shell restarted cleanly.

## 2026-12-01 — Show scroll hints beside EasyEffects presets

The [Audio picker](../src/audio/AudioPresetView.qml) shows static side chevrons
when multiple presets can scroll. Wheel and drag input cover the full row.
The [Audio suite](../tests/audio/tst_audio_presets.qml) checks visibility,
wheel input over both chevrons, and passive clicks.

All nine Qt Quick suites, 103 Python tests, and 12 Node test files passed.
Installed revision 44 with backup `backups/20261201-102259/`. On eDP-2 in Island
mode, a virtual wheel over the left chevron switched presets and over the
right restored the original. EasyEffects confirmed both changes. See the
[desktop capture](../review-assets/audio-preset-scroll-hints.png).

## 2026-12-01 — Complete micro-interaction feedback audit and fix pill drag regression

Reviewed Dynamic Island after the animation cleanup (`613843a`–`7617b66`) and prior micro-interaction passes (`a9dfd22`, `8b4aa7b`), implementing only missing feedback on state/async operations and fixing two regressions while leaving high-frequency/keyboard actions and spatial tiles immediate:

- **Display Revert vs Keep attribution**: Scoped `submitState` in [DisplayView.qml](../src/display/DisplayView.qml) by `lastRequestAction` so `displayRevert` spins only during `"revert"` requests, `displayKeep` spins only during `"confirm"`, and `displayApply` does not spin on `"revert"`.
- **Hardware async write/read feedback & keyboard gating**: Added `"hardwareBiosRestored"` in [en.json](../src/i18n/en.json) (JSON has no comment syntax; documented here). Updated [HardwareView.qml](../src/hardware/HardwareView.qml) so manual `hardware.reload` clicks confirm `"loading" -> "success"` while automatic tab-open `status` reads stay silent; wired `hardware.bios` (`Use BIOS curve for this fan`) to `"loading" -> "success"` (`BIOS curve restored`, `1800 ms` auto-clear, cleared on curve edits or section/visibility resets); added a fixed-slot `14x16` `✓` confirmation indicator (`hardware.slash.brightness.confirmed`, `Style.duration(160)` `Easing.OutCubic` opacity/`0.9 -> 1` scale, immediate on keyboard steps) next to `hardware.slash.brightness` so the slider never shifts; and gated `effectControl` and `slashMode` disclosure chevrons with `!view.hub.instantPanelChange` (plus `instantActivation: true` and `withoutPanelMotion` Escape handling on `slashMode`).
- **Compact pill drag regression**: Replaced leftover `positionSpring.stop()` with `pillPosition.stop()` in `CompactPill`'s drag `MouseArea.onPressed` in [Osd.qml](../src/shell/Osd.qml) so pressing a reorderable compact pill stops active `CompactGeometryAnimation` cleanly without throwing a `ReferenceError`.
- **Tests**: Added `test_revertLoadingDoesNotSpinKeep` in [tst_display_view.qml](../tests/display/tst_display_view.qml) and `test_reloadBiosAndSlashBrightnessFeedback` (plus `instantPanelChange` test support) in [tst_keyboard_color.qml](../tests/hardware/tst_keyboard_color.qml).

Verified with `/usr/lib/qt6/bin/qmllint` on `src/display/DisplayView.qml`, `src/hardware/HardwareView.qml`, and `src/shell/Osd.qml` (exited `0`, pre-existing unresolved `qs.Commons`/`Quickshell` import warnings only), all 9 offline Qt Quick suites (`python tools/check.py qml`: 22 agents, 15 audio, 9 display, 19 hardware, 22 layout, 35 music, 13 notifications, 6 settings, 13 timer — all passing), Python (`python tools/check.py python`: 103 passed), and Node (`python tools/check.py node`: 15 passed). Installed with `python install.py --restart-shell` (backup `backups/20261201-100839/`) and verified live `omarchy-shell island expand` / `openCategory hardware` / `openCategory displays` / `collapse` / `state` settled to `expanded: false`, `morph: 0`. Manual visual feel-check of `DisplayRevert`, `Hardware` Reload/BIOS/Slash brightness confirmations, and compact pill drag-to-reorder on the desktop remains for the user.

## 2026-12-01 — Add crisp micro-interaction feedback for copy, save, and inline status changes

Added grayscale, non-blocking, reduced-motion-safe micro-interaction feedback across Dynamic Island copy, settings save, and inline status transitions:

- **Confirmation strings**: Added `settingsSaved`, `noticeAllMarkedRead`, `noticeMarkedRead`, `noticeAcknowledged`, and `hardwareTransferDone.{copy,paste,save,load}` in [en.json](../src/i18n/en.json) (JSON has no comment syntax; documented here).
- **Settings save confirmation**: Added a fixed-slot `settings.savedBadge` (`✓ Saved`) header receipt in [SettingsView.qml](../src/settings/SettingsView.qml) triggered on preference changes (Shape, Position, Compact width, Preferred activity, Order, Reorder Up/Down, Reduce motion, and Shortcut completion) using `Style.duration(160)` `Easing.OutCubic` opacity/`0.95 -> 1` scale transitions, immediate settle under keyboard activation or reduced motion, a retargeted `0.72 -> 1` opacity ack (`Style.duration(120)`) on rapid repeat saves, and non-blocking `1400 ms` auto-clear.
- **Hardware transfer & Slash inline status**: Wired `hardware.copy`, `hardware.paste`, `hardware.save`, `hardware.load`, `hardware.slash.enabled`, and `hardware.slash.mode` in [HardwareView.qml](../src/hardware/HardwareView.qml) to inline `loading -> success` `IslandButton.submitState` transitions with transient `Copied` / `Pasted` / `Saved` / `Loaded` labels (`1400 ms` transfer / `1200 ms` Slash auto-clear) that reset cleanly on repeat actions, errors, section switches, or hiding without locking repeat triggers.
- **Agents, Notifications & Timer inline status**: Added transient `Follow this session` inline `success` confirmation (`1400 ms`) and `0.985` pointer-only row press compression (`Style.duration(120)`, `Easing.OutCubic`) in [AgentView.qml](../src/agents/AgentView.qml). Added `notice.markAllDone` (`✓ All read`), per-row `notice.confirmed.<key>` (`Read` / `Acknowledged`) receipts, `Style.duration(160)` `Easing.OutCubic` unread dot exit and disclosure `Chevron` rotation in [NotificationView.qml](../src/notifications/NotificationView.qml) (capturing owner/confirmation state prior to synchronous filtered delegate removal). Added `Style.duration(140)` color and `Style.duration(160)` `0.65 -> 1` opacity transitions on `timer.status` pause/resume changes in [TimerView.qml](../src/timer/TimerView.qml) without animating per-second countdown ticks.
- **Tests**: Added QML assertions for settings save receipts and rapid repeats, curve transfer copy/save and Slash inline feedback, agent follow confirmation, and notification read/acknowledge/mark-all-read feedback in [tst_settings.qml](../tests/settings/tst_settings.qml), [tst_keyboard_color.qml](../tests/hardware/tst_keyboard_color.qml), [tst_agents.qml](../tests/agents/tst_agents.qml), and [tst_notification_view.qml](../tests/notifications/tst_notification_view.qml).

Verified with `/usr/lib/qt6/bin/qmllint` on all 5 modified QML files (`0` errors), all 9 offline Qt Quick suites (`python tools/check.py qml`: 22 agents, 15 audio, 8 display, 18 hardware, 22 layout, 35 music, 13 notifications, 6 settings, 13 timer — all passing), Python (`python tools/check.py python`: 103 passed), and Node (`python tools/check.py node`: 15 passed). Installed with `python install.py --restart-shell` (backup `backups/20261201-095737/`) and verified live `omarchy-shell island expand` / `selectTab configuration` / `collapse` / `state` settled back to `expanded: false`, `morph: 0`. Manual visual feel-check of the `Saved` header badge, `Copied`/`Saved` curve buttons, notification read/chevron transitions, and timer pause/resume status on the desktop remains for the user.

## 2026-11-30 — Add tactile micro-interactions for buttons, toggle switch, and async submit states

Added grayscale, reduced-motion-safe tactile micro-interactions across Dynamic Island controls:

- **Buttons & shell controls**: Updated [IslandButton.qml](../src/shell/IslandButton.qml) to apply pointer-only press compression (`scale: 0.97`, `Style.duration(120)`, `Easing.OutCubic`) and border color transitions (`Style.duration(120)`) on the button root (keeping `caption` as `children[0]` and leaving root `opacity` free of `Behavior` for `CarouselButton`), plus an opt-in `submitState` (`"idle" | "loading" | "success"`) with an inline grayscale orbiting dot spinner, static reduced-motion fallback, and `0.9 -> 1` `✓` confirmation (`Style.duration(160)`). Aligned inline `Action` and `Control` components in [Osd.qml](../src/shell/Osd.qml) (`0.97` pointer press scale and `Style.duration(120)` `Easing.OutCubic` border transition).
- **Toggle switch & shortcut submit**: Upgraded `motionSwitch` in [SettingsView.qml](../src/settings/SettingsView.qml) with a GPU `Translate` thumb slide (`Style.duration(150)`, `Easing.OutCubic`), pointer-only thumb press compression (`0.92`, `Style.duration(110)`), 1:1 drag tracking, and immediate settle on keyboard toggles or reduced motion. Wired shortcut `Choice` buttons to `"loading"` / `"success"` states and added a `0.6 -> 1` opacity reveal on `shortcutResultCaption`.
- **Form/apply submit lifecycles & status reveals**: Added `displayApplied`, `hardwareApplying`, and `hardwareApplied` strings in [en.json](../src/i18n/en.json) (JSON has no comment syntax; documented here). Wired loading-to-success transitions and transient confirmation resets in [DisplayView.qml](../src/display/DisplayView.qml) (keying status reveals on semantic `statusPhase` so 1s countdown ticks do not re-trigger) and [HardwareView.qml](../src/hardware/HardwareView.qml) (plus `Style.duration(160)` `Easing.OutCubic` rotation on effect/Slash chevrons and opacity reveals on feedback captions), and added an opacity reveal on `audioPresetsMessage` in [AudioPresetView.qml](../src/audio/AudioPresetView.qml).
- **Tests**: Added QML assertions for switch thumb motion, shortcut submit lifecycle, Display apply-confirm-success lifecycle, Hardware fan curve apply/error reset, and reduced-motion behavior in [tst_settings.qml](../tests/settings/tst_settings.qml), [tst_display_view.qml](../tests/display/tst_display_view.qml), and [tst_keyboard_color.qml](../tests/hardware/tst_keyboard_color.qml).

Verified with `/usr/lib/qt6/bin/qmllint` on the 6 modified QML files (`0` syntax/error lines; pre-existing unresolved `qs.Commons` / `Quickshell` import warnings only), all 9 offline Qt Quick suites (`python tools/check.py qml`: 21 agents, 15 audio, 8 display, 17 hardware, 22 layout, 35 music, 12 notifications, 5 settings, 13 timer — all passing), Python (`python tools/check.py python`: 103 passed), and Node (`python tools/check.py node`: 15 passed). Installed with `python install.py --restart-shell` (backup `backups/20261130-184417/`) and verified live `omarchy-shell island expand` / `selectTab configuration` / `collapse` / `state` settled back to `expanded: false`, `morph: 0`. Manual visual feel-check of pointer press compression, Reduce motion switch slide, and loading-to-success transitions on the desktop remains for the user.

## 2026-11-30 — Align pageReveal easing and duration with codebase standard

Updated `pageReveal` in [Osd.qml](../src/shell/Osd.qml) from `Style.duration(200)`
with `Easing.OutSine` to `Style.duration(160)` with `Easing.OutCubic` (matching
[AgentView.qml](../src/agents/AgentView.qml)) per
[plan 007](../animation-plans/007-page-reveal-cohesion.md), preserving `panelFade`,
`settlePage()`, and `revealPage()`.

Passed `/usr/lib/qt6/bin/qmllint src/shell/Osd.qml` (exited `0`; 0 syntax errors
and 0 warnings on `pageReveal`) and all 9 offline Qt Quick suites
(`python tools/check.py qml`: 21 agents, 15 audio, 7 display, 16 hardware, 22
layout, 35 music, 12 notifications, 4 settings, 13 timer). Installed the plugin
(`python install.py --restart-shell`, backup `backups/20261130-130004/`) and
verified live `omarchy-shell island expand` / `selectTab configuration` /
`selectTab activity` / `collapse` / `state` transitions back to collapsed state
(`expanded: false`, `morph: 0`). Manual visual feel-check of switching tabs inside
the expanded Dynamic Island remains for the user.

## 2026-11-30 — Tighten notificationBell rotation timing and easing

Updated `notificationBell` `SequentialAnimation on rotation` in [Osd.qml](../src/shell/Osd.qml)
from hardcoded `Linear` segments (`80 + 140 + 100 = 320ms`) to `Style.duration(60)`,
`Style.duration(100)`, and `Style.duration(80)` (`240ms` total) with `Easing.OutCubic`
per [plan 006](../animation-plans/006-notification-bell-animation.md), preserving
`running: root.motionEnabled && root.transientNotificationActive`, `loops: 1`, and
`to:` rotation targets (`-12`, `12`, `0`).

Passed `/usr/lib/qt6/bin/qmllint src/shell/Osd.qml` (exited `0`; 0 syntax errors
and 0 warnings on `notificationBell`) and all 9 offline Qt Quick suites
(`python tools/check.py qml`: 21 agents, 15 audio, 7 display, 16 hardware, 22
layout, 35 music, 12 notifications, 4 settings, 13 timer). Installed the plugin
(`python install.py --restart-shell`, backup `backups/20261130-125340/`) and
verified live `omarchy-shell island expand` / `collapse` / `state` transitions
back to collapsed state (`expanded: false`, `morph: 0`). Manual visual feel-check
of a transient notification bell shake on the desktop remains for the user.

## 2026-11-30 — Tighten HubSurface ResizeAnimation easing and duration

Updated `ResizeAnimation` in [HubSurface.qml](../src/shell/HubSurface.qml) from
`Style.duration(280)` with `Easing.InOutSine` to `Style.duration(220)` with
`Easing.OutCubic` per [plan 005](../animation-plans/005-hub-surface-resize-easing.md),
preserving `morphAnimation`, `widthAnimation`, and `heightAnimation` targets.
Documented the updated panel resizing timing in [DESIGN.md](../DESIGN.md) and
[README.md](../README.md).

Passed `/usr/lib/qt6/bin/qmllint src/shell/HubSurface.qml` (exited `0`;
unresolved `qs.Commons` / `Style` import warnings only) and all 9 offline Qt
Quick suites (`python tools/check.py qml`: 21 agents, 15 audio, 7 display, 16
hardware, 22 layout, 35 music, 12 notifications, 4 settings, 13 timer). Installed
the plugin (`python install.py --restart-shell`, backup
`backups/20261130-124900/`) and verified live `omarchy-shell island expand` /
`collapse` / `state` transitions back to collapsed state (`expanded: false`,
`morph: 0`). Manual visual feel-check on the desktop remains for the user.

## 2026-11-30 — Tighten CompactGeometryAnimation easing and duration

Updated `CompactGeometryAnimation` in [Osd.qml](../src/shell/Osd.qml) from
`Style.duration(280)` with `Easing.InOutSine` to `Style.duration(220)` with
`Easing.OutCubic` per [plan 004](../animation-plans/004-compact-geometry-easing.md),
preserving `moveCompactGeometry` and `compactMotionEnabled` gating. Documented
the updated compact pill movement timing in [DESIGN.md](../DESIGN.md).

Passed `/usr/lib/qt6/bin/qmllint src/shell/Osd.qml` (0 syntax errors; 0 warnings
on `CompactGeometryAnimation`) and all 9 offline Qt Quick suites
(`python tools/check.py qml`: 21 agents, 15 audio, 7 display, 16 hardware, 22
layout, 35 music, 12 notifications, 4 settings, 13 timer). Installed the plugin
(`python install.py --restart-shell`, backup `backups/20261130-124305/`) and
verified live `omarchy-shell island expand` / `collapse` / `state` transitions
back to collapsed state (`expanded: false`, `morph: 0`). Manual visual
feel-check on the desktop remains for the user.

## 2026-11-30 — Use subtle press scale on IslandButton

Updated `caption` press `scale` in [IslandButton.qml](../src/shell/IslandButton.qml)
from `0.88` to `0.96` per [plan 003](../animation-plans/003-island-button-press-scale.md)
while keeping `Behavior on scale` (`Style.duration(100)` with `Easing.OutCubic`)
and `Osd.qml` inline `Control` buttons unchanged.

Passed `/usr/lib/qt6/bin/qmllint src/shell/IslandButton.qml` (exited `0`;
unresolved `qs.Commons` / `Style` import warnings only) and all 9 offline Qt
Quick suites (`python tools/check.py qml`: 21 agents, 15 audio, 7 display, 16
hardware, 22 layout, 35 music, 12 notifications, 4 settings, 13 timer). Installed
the plugin (`python install.py --restart-shell`, backup
`backups/20261130-123340/`) and verified live `omarchy-shell island expand` /
`collapse` / `state` transitions back to collapsed state (`expanded: false`,
`morph: 0`). Manual visual feel-check on the desktop remains for the user.

## 2026-11-30 — Switch panelFade to OutCubic and tighten duration

Updated `panelFade` in [Osd.qml](../src/shell/Osd.qml) from `Easing.InOutSine`
and `240 ms` / `150 ms` to `Easing.OutCubic` and `180 ms` open / `130 ms` close
per [plan 002](../animation-plans/002-panel-fade-easing.md) (leaving `pageReveal`
unchanged for plan `007`). Documented the updated fade timing in
[DESIGN.md](../DESIGN.md).

Passed `/usr/lib/qt6/bin/qmllint src/shell/Osd.qml` (0 syntax errors; 0 warnings
on `panelFade`) and all 9 offline Qt Quick suites (`python tools/check.py qml`:
21 agents, 15 audio, 7 display, 16 hardware, 22 layout, 35 music, 12
notifications, 4 settings, 13 timer). Installed the plugin
(`python install.py --restart-shell`, backup `backups/20261130-122931/`) and
verified live `omarchy-shell island expand` / `collapse` / `state` transitions
back to collapsed state (`expanded: false`, `morph: 0`). Manual visual
feel-check on the desktop remains for the user.

## 2026-11-30 — Tighten hub surface morph duration and easing

Updated `morphAnimation` in [HubSurface.qml](../src/shell/HubSurface.qml) from
`360 ms` / `300 ms` with `Easing.InOutSine` to `260 ms` expand / `220 ms`
collapse with `Easing.OutCubic` per [plan 001](../animation-plans/001-hub-surface-morph-easing.md)
(leaving `ResizeAnimation` unchanged for plan `005`). Updated the matching
`SharedSurface` assertions in [tst_surface.qml](../tests/layout/tst_surface.qml)
and documented the timing in [DESIGN.md](../DESIGN.md) and [README.md](../README.md).

Passed 22 layout Qt results (`python tools/check.py qml layout`) and all 9
offline Qt Quick suites (`python tools/check.py qml`: 21 agents, 15 audio,
7 display, 16 hardware, 22 layout, 35 music, 12 notifications, 4 settings,
13 timer). Installed the plugin (`python install.py`, backup
`backups/20261130-122445/`) and restarted Omarchy Shell; `omarchy-shell island`
`expand` / `collapse` / `state` verified live transitions back to collapsed
state. Manual visual feel-check on the desktop remains for the user.

## 2026-11-30 — Preserve hover-preview dismissal through display confirmation

[Osd.qml](../src/shell/Osd.qml) now enters display confirmation via
`openCategory("displays", root.hoverPreview)` instead of dropping hover-preview
ownership, and re-arms `focusGrab` when confirmation ends if the compositor
cleared the grab during reload. [HubTransitions.qml](../src/shell/HubTransitions.qml)
re-evaluates `syncPointer()` when `closeProtected` lifts on an open preview so
leaving during or after confirmation closes the expanded island automatically.

Added three regression cases in [tst_hub_transitions.qml](../tests/layout/tst_hub_transitions.qml).
Passed 22 layout/hub Qt results and 7 [display Qt results](../tests/display/tst_display_view.qml)
(`python tools/check.py qml layout display`), and all 12 Node model suites (15 test
items via `python tools/check.py node`). On the live desktop (`eDP-2`, single
connected output), `python tests/live_input.py` passed in both Island and Notch
appearances, and a live virtual-pointer check verified hover → Displays → real
refresh-rate preview/confirm (120 Hz → 60 Hz) → unhover auto-close both when
leaving after **Keep changes** and when already outside when confirmation ends.
Restored the original 60 Hz layout (`island-displays.json`), cursor, and
collapsed state. Output-migration hold behavior was covered in Qt tests with one
physical display connected.

Installed and restarted Omarchy Shell. The backup is `backups/20261130-104436/`.

## 2026-11-30 — Centralize shared hub preview and focus transitions

[HubTransitions.qml](../src/shell/HubTransitions.qml) owns preview entry,
pointer dismissal, focused previews, explicit opens, and cancellation on
output changes. [Osd.qml](../src/shell/Osd.qml) applies focus, hit testing,
the selected page, and surface geometry. The display controller retains
ownership of rollback.

Passed 19 [layout Qt results](../tests/layout/), including stale pointer exit,
header focus, display hold, and output relocation. The [isolated compact
layout check](../tests/layout/compact_runtime.py) passed in both appearances.
The integrated run passed 103 Python tests, 12 Node suites and 142 Qt results.

The [desktop pointer check](../tests/live_input.py) passed hover, header focus,
dismissal, explicit opening, and click-through in Island and Notch on eDP-2.
The fixture now accounts for nonzero monitor origins. The occupancy regression
uses the merged QML pointer binding, which avoids reading stale input during a
hover signal. Output relocation was covered in Qt with one desktop output
connected. The installed Hardware tab loaded keyboard, profiles, and Slash
status in a read-only smoke check.

Installed and restarted Omarchy Shell. The backup is `backups/20261130-094017/`.

## 2026-11-30 — Limit keyboard RGB transactions and fan telemetry

[Hardware.py](../src/hardware/Hardware.py) reads and verifies the keyboard
alone during RGB transactions. [HardwareView.qml](../src/hardware/HardwareView.qml)
merges the partial readback with the existing snapshot. Periodic telemetry
starts on entering Fans and runs while it is visible.

Passed 24 [Python Hardware tests](../tests/unit/python/test_hardware.py) and 16
[Hardware Qt results](../tests/hardware/tst_keyboard_color.qml). The mocked RGB
path used eight ASUS subprocess calls, including two writes and no fan, Slash,
or sensor reads. Timing and call counts on physical hardware were not measured.

Installed and restarted Omarchy Shell. The backup is `backups/20261130-093410/`.

## 2026-11-30 — Share one Codex discovery traversal per poll

[AgentStatus.py](../src/agents/AgentStatus.py) uses [CodexStatus.py](../src/agents/CodexStatus.py)
to inspect the bound session and discover other logs in one process-tree walk.
The bound check matches an exact inode. Automatic discovery uses qualifying
rollout paths under the sessions directory.

Passed 41 targeted Python checks. The [process fixture](../tests/unit/python/test_agent_status.py)
recorded one enumeration for bound and discovered sessions, covered an
out-of-tree inode, log replacement, malformed binding fallback, and exit.

The [desktop monitor check](../tests/live_agent_monitor.py) passed for toggle,
restart, retry cancellation, and restoration of the original enabled state.

Installed and restarted Omarchy Shell. The backup is `backups/20261130-093410/`.

## 2026-11-30 — Refresh Agents capacity at quota resets

[IslandModel.js](../src/shell/IslandModel.js) projects quota availability
from the reports selected during session consolidation. [Osd.qml](../src/shell/Osd.qml)
uses the existing wall clock for countdowns and republishes the Agents cluster
when snapshots, following, or elapsed reset deadlines change.

The [Agents Qt checks](../tests/agents/tst_agents.qml) verified zero publications
between resets, a status update at reset, stable session rows and delegates,
clock reversal, and fresh reports. All 21 Agents Qt results and all 12 Node
suites passed.

Installed and restarted Omarchy Shell. The backup is `backups/20261130-093410/`.

## 2026-11-30 — Reconcile notification history in batches

[Notifications.qml](../src/notifications/Notifications.qml) caches the
redacted daemon snapshot and signals quiet history, closures, and restored
history. [Osd.qml](../src/shell/Osd.qml) and [IslandModel.js](../src/shell/IslandModel.js)
reconcile a changed snapshot once, preserve live preview admission and saved
read state, and prune rows at their next expiry. The old startup timer fired once.

The [isolated Quickshell test](../tests/notifications_runtime/run.py) observed one
queue update for 40 quiet rows and zero queue updates or cache rebuilds over 50
unchanged requests. The [queue tests](../tests/unit/node/test_notification_queue.mjs),
12 notification Qt Quick checks, [live previews](../tests/live_notification.py),
and [live DND](../tests/live_dnd.py) passed.

Installed and restarted Omarchy Shell. The backup is `backups/20261130-093410/`.

## 2026-11-30 — Stop the agent monitor when the island is off

[Osd.qml](../src/shell/Osd.qml) waits for saved preferences before starting
`AgentStatus.py`. Turning the island off stops the follower and cancels any
scheduled retry. Turning it back on resumes monitoring.

Passed 40 targeted Python checks, 20 Agents Qt checks, and the
[desktop lifecycle check](../tests/live_agent_monitor.py) for enabled retry,
disabled retry cancellation, and toggle stop and resume. Installed and
restarted Omarchy Shell with backup `backups/20261130-071726/`. The installed
QML matched source, and the live check restored the user's disabled setting.

## 2026-11-30 — Use percentage brightness on the ASUS Fn keys

The [GA403UV hwdb entry](../src/hardware/90-island-ga403uv-keyboard.hwdb) routes
Fn+F2/F3 around the ASUS driver's native brightness handler. The
[Hyprland bindings](../HARDWARE.md) call [Hardware.py](../src/hardware/Hardware.py)
under the panel's write lock, preserve the selected Static color, and show
the verified 10-point step in the OSD. Animated effects use native levels.

Installed and restarted Omarchy Shell with backup
`backups/20261130-064922/`. The original local bindings are backed up as
`~/.config/hypr/bindings.lua.island-20261130-064928-372866`. Installed and
applied the udev entry to the built-in keyboard, then confirmed both physical
keys with the user. Hyprland config validation passed. Live binding commands
verified 37% → 47% → 37%, Off → 10%, the native Breathe step, and OSD events.
The live check restored lighting and verified the original Slash and fan state.
Passed 26 targeted [Python checks](../tests/unit/python/test_hardware.py)
and 15 [Hardware Qt checks](../tests/hardware/tst_keyboard_color.qml).
The full Python run still had seven existing EasyEffects failures and errors.

## 2026-11-30 — Add percentage brightness for Static keyboard RGB

[HardwareView.qml](../src/hardware/HardwareView.qml) adds live drag, 1% arrow
steps, exact entry and 20–100% presets. [Hardware.py](../src/hardware/Hardware.py)
scales the Static color at ASUS High, uses native Off at 0%, and atomically
saves the original color and percentage after verified readback. Animated
effects use native levels. See the [Hardware guide](../HARDWARE.md).

Passed 100 Python checks, 12 Node suites and 134 Qt Quick checks, including
percentage validation, endpoints, presets, rapid updates, error retry and
effect switching in the [bridge tests](../tests/unit/python/test_hardware.py)
and [Hardware Qt checks](../tests/hardware/tst_keyboard_color.qml). Installed
and restarted Omarchy Shell with backup `backups/20261130-000532/`. The
[live check](../tests/live_hardware.py) reached 71% during a held drag, then
verified 37% as RGB [94, 0, 0] at High on eDP-2. It preserved the fan draft and
Slash light, recovered 37% after shell restart, showed a subsequent external
change on reopen, and restored the original hardware settings. See the
[panel capture](../review-assets/hardware-keyboard-brightness-live.png) and
[verification record](../review-assets/hardware-keyboard-brightness-verification.json).
ASUS also read back the expected bytes at 20%, 60% and 100% and Off at 0%.
Physical observation of visible dimming remains pending.

## 2026-11-28 — Dismiss the expanded hover preview on pointer exit

[Osd.qml](../src/shell/Osd.qml) keeps hover dismissal active through header
navigation while allowing clicked controls to take keyboard focus. A hover
preview also closes when the hub changes output. Explicit opens and display
confirmation retain their own lifetime. [Settings](../src/settings/SettingsView.qml)
and [Timer](../src/timer/TimerView.qml) carry the same behavior through timer setup.

The [live input regression](../tests/live_input.py) reproduced the stuck preview
after clicking Audio on the prior build. On the installed fix, the pointer test
passed with both appearances, covering Audio, Hardware, Displays, Settings,
Notifications, click-through, explicit opening and follow-focus output
relocation. It restored the display and appearance settings and left the hub
collapsed. All 96 Python tests, 12 Node suites and 131 Qt Quick checks passed.
Installed and restarted Omarchy Shell with backup `backups/20261128-212530/`.

## 2026-11-28 — Add refresh-rate selection to Displays

[DisplayView.qml](../src/display/DisplayView.qml) offers Hyprland's advertised
refresh rates for the selected output's current resolution.
[DisplayController.py](../src/display/DisplayController.py) stages the mode,
checks the live resolution and rate, and saves the choice only after
confirmation. Unit checks cover fractional rates, unsupported modes, failed
readback, explicit revert and persistence. The
[Qt Quick check](../tests/display/tst_display_view.qml) covers the keyboard path.

Passed 96 Python tests, 12 Node suites and 131 Qt Quick checks. Installed
revision 43 with backup `backups/20261128-210730/` and restarted Omarchy Shell.
On eDP-2, the live selector staged 60 Hz from 120 Hz at 2880 × 1800.
Applying switched the mode, Revert restored 120 Hz, and a confirmed 60 Hz mode
survived the shell restart. Restored the original rates and display layout.
Hyprland reported no config errors. [Desktop capture](../review-assets/display-refresh-live.png).

## 2026-11-28 — Add display arrangement and recovery

The [Displays panel](../src/display/DisplayView.qml) stages output power,
position and orientation. [DisplayController.py](../src/display/DisplayController.py)
reads back Hyprland's live layout, manages the independent 15-second preview,
and atomically saves confirmed overrides. The [Lua hook](../src/display/DisplayRules.lua)
keeps the user's monitor rules and applies a temporary fallback when the saved
enabled displays disappear.

Passed 95 Python, 12 Node and 130 Qt Quick checks. The [nested Hyprland test](../tests/display_runtime/controller.py)
verified removal of the only enabled temporary output, reconnection, preview
cancellation and saved-layout recovery in a fresh compositor. The [Wayland check](../tests/display_runtime/run.py)
verified hub and pinned window remapping without a visibility binding loop. The physical
desktop checks covered all three displays, keyboard confirmation on a fallback
screen, shell restart, DP-3 rotation and automatic revert on eDP-2. Cable
removal and fresh compositor startup were tested in the nested session.

Installed revision 42 with backup `backups/20261128-205352/` and restarted
Omarchy Shell. Hyprland config validation passed. The original live layout
was restored and `monitors.lua` matched its original bytes. See the
[verification record](../review-assets/displays-verification.json) and
[Island](../review-assets/displays-island-live.png) and
[Notch](../review-assets/displays-notch-live.png) captures.

## 2026-11-26 — Keep Slash brightness changes from powering on the lid light

ASUS can turn on the Slash LED when handling a brightness write while off.
[Hardware.py](../src/hardware/Hardware.py) now checks power before changing
brightness or animation, and [HardwareView.qml](../src/hardware/HardwareView.qml)
disables both controls while the light is off. The power control stays available.

All 20 targeted Python and 12 Hardware Qt Quick checks passed. Installed and
restarted the shell with backup `backups/20261126-112400/`. The
[live check](../review-assets/hardware-slash-verification.json) confirmed the
off-state control behavior, reapplied power, brightness and animation, and
restored the original settings. Updated the Island and Notch captures below.

## 2026-11-26 — Add Slash light controls to Hardware

[Hardware → Slash light](../src/hardware/HardwareView.qml) controls the
GA403UV lid LED bar's power, brightness and animations. The [ASUS bridge](../src/hardware/Hardware.py)
backs up and verifies each targeted Slash property write. The [hardware guide](../HARDWARE.md)
documents operation and how to rerun the checks.

All 84 Python tests, 12 Node suites and 124 Qt Quick checks passed. Installed
revision 41 and restarted the shell. The final backup is `backups/20261126-112030/`.
Installed source, bridge and translations match the feature files. Deployment
retained the installed Audio helper because the workspace has a pending Audio edit.
The [live verifier](../tests/live_hardware.py) exercised on/off, brightness and
animation over Wayland on eDP-2 and verified ASUS readback, keyboard and fan
isolation, and restoration of the original light settings. Reviewed the
[Island](../review-assets/hardware-slash-live.png) and
[Notch](../review-assets/hardware-slash-notch-live.png) captures. The test
[records daemon state](../review-assets/hardware-slash-verification.json);
physical light output was outside the screen capture.

## 2026-11-26 — Show the Hermes Agent mark

[AgentProviderIcon.qml](../src/agents/AgentProviderIcon.qml) uses the bundled
[Hermes mark](../src/agents/agent-logos/hermes.png) in the Agents list and compact
provider badges. The 72 px image comes from Hermes' white brand artwork and keeps
its [upstream attribution](../src/agents/agent-logos/hermes-LICENSE.txt).

All 20 Agents Qt Quick checks and both Python installer checks passed. The
[provider test](../tests/agents/tst_provider_motion.qml) confirmed that Qt loads
the Hermes asset from a staged bundle. Installed revision 41 with
`python -B install.py --restart-shell` and backup `backups/20261126-101603/`.
Verified the [live Hermes row](../review-assets/hermes-provider-live.png) on
eDP-2 in Island mode and restored the collapsed view.

## 2026-11-26 — Detect running Hermes Agent sessions

[HermesStatus.py](../src/agents/HermesStatus.py) reads Hermes' open-session
registry and gateway work count. [AgentStatus.py](../src/agents/AgentStatus.py)
includes them in the normal Agents feed. Linux process start times keep stale
leases and recycled PIDs from appearing live. The [plugin manifest](../tools/layout.py)
and [standalone harness installer](../install_harnesses.py) both ship the reader.

All 81 Python checks, 12 Node suites, and 19 Agents Qt Quick checks passed.
[Hermes lifecycle tests](../tests/unit/python/test_hermes_status.py) used fixtures
for gateway activity, process exit, PID reuse, and malformed files. Installed
revision 41 with `python -B install.py --restart-shell` and backup
`backups/20261126-094845/`. The live Agents panel on eDP-2 listed the exact
already-open Hermes CLI session as Ready with no Hermes restart. Gateway activity
was checked with fixtures. The update used the deployed Audio helper during staging
because the repository copy had an unrelated local edit.

## 2026-11-25 — Show three Audio presets with fading edges

The [Audio picker](../src/audio/AudioPresetView.qml) shows the centered preset
and one neighbor on each side. Button opacity follows its scroll position,
and a horizontal alpha gradient feathers text and outlines into the glass.
Software rendering uses the button fade. The [shared button](../src/shell/IslandButton.qml)
keeps faded presets reachable by Tab while hiding their pointer targets.

All eight Qt Quick suites, both installer manifest checks, and all 12 Node
test files passed. The [Audio tests](../tests/audio/tst_audio_presets.qml) cover
the three-slot limit through the seam, the fade handoff, short lists, and a
width change. Installed revision 41 with backup `backups/20261125-003123/`.
Confirmed on eDP-2 in Island mode [at rest](../review-assets/audio-presets-three-at-rest.png)
and [during a virtual-pointer drag](../review-assets/audio-presets-three-fading.png).
The live check preserved the confirmed EasyEffects preset.

## 2026-11-25 — Loop and smooth the EasyEffects preset carousel

The [Audio picker](../src/audio/AudioPresetView.qml) loops in both directions with
the wheel or a drag. It centers the nearest preset and applies it after scrolling
settles. Mouse-wheel ticks glide from the current position and accumulate during
quick scrolling. Click to center and apply a preset, or use Tab and Enter or
Space. Apply feedback sits below the strip and appears only for slower switches.

All eight Qt Quick suites passed, including the [Audio tests](../tests/audio/tst_audio_presets.qml)
for both wrap directions, drag, wheel animation, reduced motion, keyboard focus,
readback failures, and queued switches. All 77 Python checks and 12 Node test
files passed. Installed revision 40 with `python -B install.py --restart-shell`
and backup `backups/20261125-000153/`. On HDMI-A-1, Wayland wheel input switched
and restored a real preset with EasyEffects readback in both
[Island](../review-assets/audio-presets-loop-island.png) and
[Notch](../review-assets/audio-presets-loop-notch.png). The original appearance,
preset, and pointer were restored. The live check used a virtual wheel.

## 2026-11-24 — Scroll EasyEffects presets horizontally

The [Audio picker](../src/audio/AudioPresetView.qml) now lays out presets in one
horizontal row. It scrolls with the wheel or a drag, shows a scrollbar when the
row overflows, and reveals the confirmed selection on open. Tabbing reveals
offscreen options. The [shared button](../src/shell/IslandButton.qml) uses its
usual centered caption in the strip.

All Qt Quick suites passed, including [Audio tests](../tests/audio/tst_audio_presets.qml)
for wheel, drag, keyboard focus, reopening, and selection readback. Installed
revision 38 with `python -B install.py --restart-shell`, backup
`backups/20261124-234914/`. A Wayland mouse-wheel check scrolled both ways in
[Island](../review-assets/audio-presets-horizontal-island.png) and
[Notch](../review-assets/audio-presets-horizontal-notch.png). The check read
the live preset without switching it and restored the original appearance.

## 2026-11-24 — Switch EasyEffects output presets in the Audio tab

The [Audio picker](../src/audio/AudioPresetView.qml) is always available in the
[expanded hub](../src/shell/Osd.qml). It refreshes saved names on entry, retains
keyboard focus during switching, and highlights EasyEffects' confirmed preset.
The [helper](../src/audio/EasyEffectsPresets.py) discovers presets under the XDG
data directory, launches EasyEffects hidden on demand, and targets only the
output pipeline. Both files ship through the [install manifest](../tools/layout.py).

All 77 Python tests, all 12 Node test files, and all Qt Quick suites passed.
The [isolated socket tests](../tests/unit/python/test_easyeffects_presets.py)
cover discovery, markup, same-name input presets, startup and failed readback.
The [picker tests](../tests/audio/tst_audio_presets.qml) exercise keyboard focus,
selection feedback, and reopening during a switch. EasyEffects 8.3 also passed
hidden startup, two switches, same-name input isolation, and invalid-preset
feedback on private D-Bus and PipeWire sockets with disposable presets.

Installed revision 37 with `python -B install.py --restart-shell`, backup
`backups/20261124-232118/`. The installer rolled back the initial hot reload,
then installation with a full restart succeeded. Verified hover and the speaker
button on the [live Island](../review-assets/audio-presets-island-live.png) and
[live Notch](../review-assets/audio-presets-notch-live.png). Six real presets
loaded into the picker with the existing selection outlined. The real session
was checked read-only and the original appearance was restored.

## 2026-11-20 — Start notification app groups collapsed

[Notification history](../src/notifications/NotificationView.qml) keeps app
groups closed until the user opens them. Open groups stay open across filters
and tab visits until manually closed or the shell restarts. A critical alert
in a collapsed group contributes to its Attention count.

All 12 [notification Qt checks](../tests/notifications/tst_notification_view.qml)
passed. Installed with `python -B install.py --restart-shell`, backup
`backups/20261120-080531/`. Inspected the live panel on eDP-2 with 40
notifications across three collapsed app groups, then collapsed the island.

## 2026-11-20 — Rework the Notifications tab

[Notification history](../src/notifications/NotificationView.qml) shows the
total, unread count, and attention count on collapsible app headers. Message
rows align titles and timestamps under their app. Select a message to read the
body and use its actions. Opening history reveals the active urgent message
even if its app was collapsed. The Attention filter shows the total awaiting
acknowledgement.

All 105 Qt Quick checks passed, including the [history suite](../tests/notifications/tst_notification_view.qml).
The [queue check](../tests/unit/node/test_notification_queue.mjs) and English
catalog parsing also passed. Reviewed the [sample overview](../review-assets/notifications-source-overview-SYNTHETIC.png)
and [expanded message](../review-assets/notifications-source-detail-SYNTHETIC.png)
with synthetic data rendered in Qt Quick. Installed with
`python -B install.py --restart-shell`, with backup `backups/20261120-075714/`.
Confirmed the installed view and catalog match source. Opened the 440 px live
tab on eDP-2 with 40 retained rows and collapsed it again. Group clicks,
keyboard focus, and acknowledgement were exercised in Qt Quick.

## 2026-11-20 — Group notification history by source

[NotificationView.qml](../src/notifications/NotificationView.qml) groups history
by originating app. Source headers show a notification count and can collapse or
expand their rows independently; filters, unread state, and message disclosures
continue to apply. Compact notification previews remain unchanged.

Passed all 9 [notification Qt checks](../tests/notifications/tst_notification_view.qml),
including source grouping and collapse, plus JSON parsing for the English strings.
Installed the view and English strings directly, preserving the earlier files in
`backups/notifications-source-group-20261120/`. Restarted Omarchy Shell and
visually confirmed source headers and grouped rows on eDP-2. Groups start expanded;
select a source header to collapse its rows.

## 2026-11-20 — Reserve button outlines for emphasis

[Shared buttons](../src/shell/IslandButton.qml) and
[shell controls](../src/shell/Osd.qml) stay transparent. Secondary controls sit
flat at rest. Selection, primary actions, hover, and keyboard focus use outlines. The paired
[Hardware tabs](../src/hardware/HardwareView.qml) keep their resting outlines.
[Agent rows](../src/agents/AgentView.qml) and
[notification history](../src/notifications/NotificationView.qml) return to a
flat list. Hover, keyboard focus, and open notification disclosures show outlines.

All 102 Qt Quick checks passed, including the [transport hover regression](../tests/music/tst_music.qml).
The [isolated layout check](../tests/layout/compact_runtime.py) passed for both
appearances. Installed and restarted Omarchy Shell with backup
`backups/20261120-072614/`. Visually checked all seven views on eDP-2 and
collapsed the island. See the [desktop capture](../review-assets/island-selective-outlines-live.png).

## 2026-11-20 — Outline buttons across the island

[IslandButton.qml](../src/shell/IslandButton.qml) uses transparent fills and
thin outlines for actions, tabs, and media transport. [Osd.qml](../src/shell/Osd.qml)
applies the same styling to the header, compact controls, and overflow.
[Agent rows](../src/agents/AgentView.qml),
[notification disclosures](../src/notifications/NotificationView.qml), and the
[Settings switch](../src/settings/SettingsView.qml) also use outlines.
[Hardware tabs](../src/hardware/HardwareView.qml) now inherit the shared style.

All 102 Qt Quick checks passed, including the updated [Music transport check](../tests/music/tst_music.qml).
The [isolated layout check](../tests/layout/compact_runtime.py) passed for both
appearances. Installed with the project installer and restarted Omarchy Shell.
Backup `backups/20261120-072046/`. Visually reviewed Music, Hardware, Settings,
Timer, Notifications, Agents, and overflow on eDP-2 and collapsed the island.
See the [Hardware](../review-assets/island-outline-buttons-hardware.png) and
[Timer](../review-assets/island-outline-buttons-timer.png) captures.

## 2026-11-20 — Simplify the Notifications tab

[NotificationView.qml](../src/notifications/NotificationView.qml) shows app,
time, unread or priority status, and title in each row. Select a row to reveal
its message and actions. Filters use the shared outline treatment, and the
Unread filter carries the count. The active urgent alert opens with its actions
visible when included by the filter. [Osd.qml](../src/shell/Osd.qml) gives long
history lists the hub's scrollbar.

Passed 68 Python tests, 12 Node suites, the notification policy check, and
102 Qt Quick checks. The [notification view suite](../tests/notifications/tst_notification_view.qml)
covers disclosure, plain-text titles, filters, read actions, urgent alerts, and
keyboard focus during new arrivals. The [live delivery](../tests/live_notification.py)
and [live DND](../tests/live_dnd.py) checks passed.

Installed with `python -B install.py --restart-shell`, backup
`backups/20261120-071220/`. Verified on eDP-2 that expanding a row kept it unread
and **Mark read** updated it. The temporary sample rows were removed after
capturing the [overview](../review-assets/notifications-overview-SYNTHETIC-live.png)
and [expanded row](../review-assets/notifications-expanded-SYNTHETIC-live.png).

## 2026-11-20 — Outline both Hardware tabs

[HardwareView.qml](../src/hardware/HardwareView.qml) gives both tabs a
one-pixel outline. The unselected tab uses gray, the selected tab uses a
brighter rim, and keyboard focus uses the panel's brightest ink. Both
interiors stay transparent on hover and selection.

All 10 [Hardware Qt checks](../tests/hardware/tst_keyboard_color.qml) passed,
including the new outline, hover, and keyboard activation check. Installed
with the project installer and restarted Omarchy Shell, with backup
`backups/20261120-070829/`. Verified both tab switches live on eDP-2 and
collapsed the preview. See [Keyboard RGB selected](../review-assets/hardware-tabs-both-outlined-keyboard.png)
and [Fan curves selected](../review-assets/hardware-tabs-both-outlined-fans.png).

## 2026-11-20 — Set a three-size lyric hierarchy

`MusicView.qml` renders the active lyric at 16 px, the next at 14 px, and the
third at 12 px. The Qt music suite covers all three sizes; installation and
desktop verification are pending.

## 2026-11-20 — Use outlines for the Hardware tabs

[HardwareView.qml](../src/hardware/HardwareView.qml) keeps both Hardware tab
backgrounds transparent at rest, on hover, and when selected. The existing
selected and keyboard focus outlines give the tabs their visible boundaries.

Passed all nine [Hardware Qt checks](../tests/hardware/tst_keyboard_color.qml).
Installed with the project installer and restarted Omarchy Shell. Backup
`backups/20261120-070326/`. The installed Hardware view matched source.
Clicked both tabs on eDP-2 and inspected the captures with the pointer over
Fan curves in both states. The pointer was restored and the preview collapsed.
See [Keyboard RGB selected](../review-assets/hardware-tabs-keyboard-selected.png)
and [Fan curves selected](../review-assets/hardware-tabs-fans-selected.png).

## 2026-11-20 — Simplify the Keyboard RGB overview

[HardwareView.qml](../src/hardware/HardwareView.qml) keeps the active effect,
brightness, and color presets visible. Select the effect to reveal its choices.
**Edit color** expands the [picker](../src/hardware/KeyboardColorPicker.qml),
HEX field, RGB sliders and reset for the selected color. Escape returns focus to
its disclosure button. Breathe can still edit both colors independently. See the
[hardware guide](../HARDWARE.md) for the new control locations.

Passed 68 Python tests, 12 Node suites and 98 Qt Quick checks, including the
[effect, disclosure and color tests](../tests/hardware/tst_keyboard_color.qml).
Installed with `python -B install.py --restart-shell`, backup
`backups/20261120-065530/`. On eDP-2 the default panel measured 359 logical
pixels high. The [live hardware checks](../tests/live_hardware.py) confirmed
preset, HEX, picker, reset, continuous RGB slider and brightness writes. They
also verified fan draft isolation, custom enable and BIOS restore on an
inactive profile, and all three fan selectors. Both runs restored the original
settings. See the [color readback](../review-assets/hardware-keyboard-layout-verification.json),
[overview](../review-assets/hardware-keyboard-overview-live.png), and
[expanded editor](../review-assets/hardware-keyboard-editor-live.png).

## 2026-11-19 — Add 10-second playback jumps

[MusicView.qml](../src/music/MusicView.qml) adds rewind and forward beside
play/pause. Each jump moves up to 10 seconds within the current track and uses
the seek preview while waiting for the player. Both controls require seek
support and timed progress. Their accessible names are in [en.json](../src/i18n/en.json).

Passed 35 [Qt Music checks](../tests/music/tst_music.qml), the Music model
suite, and the [private MPRIS transport test](../tests/mpris_runtime/run.py).
Qt covers narrow layouts, the start and end of a track, rapid jumps, and
pointer, keyboard, and accessible activation. The private player received
both positions with the current track ID.

Installed with `python install.py --restart-shell` and backup
`backups/20261119-233642/`. Verified the controls visually on eDP-2 and closed
the preview. Playback commands were exercised on the private player.

## 2026-11-19 — Put the active synced lyric first

[MusicView.qml](../src/music/MusicView.qml) anchors the active lyric at the
top of the expanded Music preview, followed by up to two upcoming lines.
Long active lyrics still wrap, and the preview keeps its height for short
lyrics near the end of a track.

Passed 34 Qt music checks, the Node Music model suite, and five Python lyrics
tests. The [Qt lyric checks](../tests/music/tst_music.qml) cover viewport order,
wrapping at both widths, seeking, reduced motion, and the final lyric. Installed
with `python install.py --restart-shell` and backup `backups/20261119-232758/`.
The installed QML matched source. A live capture on eDP-2 showed the active
lyric above the next two lines, and the preview was closed after the check.

## 2026-11-19 — Add live HEX display and input to Keyboard RGB

[KeyboardColorPicker.qml](../src/hardware/KeyboardColorPicker.qml) shows each
active color as uppercase `#RRGGBB` beside the presets. Enter or leave the field
to apply a complete six-digit value through the existing RGB update queue.
Either case and an optional leading `#` are accepted. Incomplete, invalid,
and canceled edits restore the current value.

Installed with `python install.py` and `omarchy restart shell`. Backup
`backups/20261119-232049/`. Passed 68 Python tests, 12 Node suites and 95 Qt Quick
checks. The [Qt color suite](../tests/hardware/tst_keyboard_color.qml) covers both
Breathe colors and HEX updates from presets, picker, numeric fields, and reset.
The [desktop check](../tests/live_hardware.py) verified that editing HEX applied
RGB `187, 0, 255` through ASUS on eDP-2, also checked the preset, picker and reset,
and restored the original settings. See the [HEX field](../review-assets/hardware-color-controls-live.png),
[picker synchronization](../review-assets/hardware-color-picker-live.png), and
[desktop results](../review-assets/hardware-color-verification.json).

## 2026-11-19 — Add keyboard RGB preset swatches

[KeyboardColorPicker.qml](../src/hardware/KeyboardColorPicker.qml) exposes ten
named swatches under each editable color, including while the custom picker is
closed. A grayscale outline marks the current preset. Swatches use the same
live updates as the picker and RGB fields.

Installed with `python install.py` and `omarchy restart shell`. Backup
`backups/20261119-231321/`. Passed 68 Python tests, 12 Node suites and 94 Qt Quick
checks. The [Qt color suite](../tests/hardware/tst_keyboard_color.qml) verifies
pointer and keyboard selection and Breathe color isolation. The [live check](../tests/live_hardware.py)
verified the purple swatch, custom picking and reset through ASUS readback on
eDP-2 and restored the original hardware settings. See the
[presets](../review-assets/hardware-color-controls-live.png),
[expanded picker](../review-assets/hardware-color-picker-live.png), and
[desktop results](../review-assets/hardware-color-verification.json).

## 2026-11-19 — Add a picker and reset to Keyboard RGB

[HardwareView.qml](../src/hardware/HardwareView.qml) and
[KeyboardColorPicker.qml](../src/hardware/KeyboardColorPicker.qml) add inline
hue, saturation and brightness selection beside the existing RGB fields.
The picker and per-color reset use the live keyboard update queue. Reset
restores primary red or secondary black and preserves the other color and
lighting settings.

Installed with `python install.py` and `omarchy restart shell`. Backup
`backups/20261119-230603/`. Passed 68 Python tests, 12 Node suites and 93 Qt Quick
checks, including the [keyboard color tests](../tests/hardware/tst_keyboard_color.qml).
The [live check](../tests/live_hardware.py) verified primary color selection and
reset through ASUS readback on HDMI-A-1 and restored the original hardware
settings. Secondary picking and reset were checked in Qt Quick with simulated
ASUS readback. See the [picker](../review-assets/hardware-color-picker-live.png),
[controls](../review-assets/hardware-color-controls-live.png), and
[desktop results](../review-assets/hardware-color-verification.json).

## 2026-11-19 — Organize feature source and project memory

Moved editable panels, models, helpers, provider assets, and translations into
`src/` by feature. Grouped unit tests under `tests/unit/` and moved desktop
verification utilities into `tools/`. [FILE_TREE.md](../FILE_TREE.md) maps each
visible element to its source and checks. The [memory index](README.md) links
the current handoff, decisions, implementation records, and prior history.

The [install map](../tools/layout.py) preserves deployed paths and stages the
same layout for offline Qt Quick checks. It includes the `AudioLevels.py`
helper already referenced by the shell. The clean commit candidate and the
working tree both passed the Python, Node, and Qt Quick suites. An isolated-home
installer run verified the 37 plugin files, clock host, notification daemon, and
backups. The isolated MPRIS transport check passed with the working tree. The
desktop remains on its existing installation.

## 2026-11-19 — Wrap long active lyrics in the expanded Music panel

`MusicView.qml` wraps the active lyric at 16 px and grows the lyrics area
to fit it, with a 12 px preview line above and below. Short lyrics use the
original three-row height. The 34 Qt music checks and the Music model test
passed, including growth, shrinkage, and scrolling at regular and narrow
widths. Installed with an Omarchy shell restart and backup
`backups/20261119-224115/`. The previously clipped lyric was verified in full
on HDMI-A-1 at the same paused position.

## 2026-11-19 — Enlarge the expanded Music lyrics

`MusicView.qml` uses 16 px for the active synced lyric and 12 px for its
neighbors. The three rows retain their 24 px height. All 33 Qt music checks
passed, and the lyric text fit at both 418 px and 270 px player widths.
Installed with an Omarchy shell restart and backup `backups/20261119-223142/`.
The installed lyrics were visually checked during live playback on HDMI-A-1.

## 2026-11-19 — Add a playback wave to the Music seek bar

The played portion of the expanded Music seek bar in `MusicView.qml` now
travels as a grayscale wave. The wave settles flat on pause and during seek
preview, and both reduced-motion settings keep the fill flat. Its leading
edge stays aligned with the playback position and seek thumb.

Installed with an Omarchy shell restart and backup `backups/20261119-222352/`.
The installed QML matches the workspace and the restarted island responds.
All 33 Qt music checks, the music model test, the isolated MPRIS transport
check, and six Python lyrics and installer checks passed. Rendered Qt frames
showed the wave moving and settling flat. The desktop player was idle, so
playback visuals were checked with a test track.

## 2026-11-19 — Track the pointer while dragging the Music seek bar

`MusicView.qml` moves the thumb, fill, and elapsed time with the pointer during
a drag. Releasing seeks once and keeps the preview visible until the player
reports its new position. `Osd.qml` keeps the hover-open panel open during the
drag and cancels the preview if the panel closes.

Installed with an Omarchy shell restart and backup `backups/20261119-220206/`.
The 32 Qt music checks, Music model tests, isolated MPRIS transport check, and
six Python lyrics and installer checks passed. Live pointer checks on HDMI-A-1
confirmed tracking in both directions and clamping past the end while held.
The live drag was canceled before release to preserve the desktop track.
The seek on release and delayed position update were checked in Qt.
See `review-assets/music-seek-drag-live.png` for three frames during the drag.

## 2026-11-19 — Animate the Music seek bar

Hovering over the Music seek bar thickens the grayscale track and reveals a
thumb. `MusicView.qml` interpolates normal playback updates over 50 ms and
settles on pause, track changes, and larger position jumps. Both reduced-motion
settings make the visual updates immediate.

Installed with an Omarchy shell restart and backup `backups/20261119-215536/`.
The 30 Qt music checks, Music model tests, isolated MPRIS transport check, and
six Python lyrics and installer checks passed. Live pointer checks on HDMI-A-1
confirmed the track grew from 5px to 7px and the thumb appeared and disappeared.
See `review-assets/music-seek-hover-live.png`. Playback interpolation was tested
with simulated position updates because the desktop player was paused.

## 2026-11-19 — Fix the expanded island width at 440px

The shared hub in `Osd.qml` settles at 440 logical pixels in Island and Notch
appearances. Height still follows the active view. Hover placement keeps the
pointer inside the panel when the compact pill is wider than the hub.

Installed with a shell restart and backup `backups/20261119-203409/`. The
isolated layout regression and live checks on eDP-2 confirmed 440px across all
seven hub views in both appearances. The cropped Hardware views were reviewed
at the live display scale. Qt surface tests, three Node suites, and 16 Python
checks passed.

## 2026-11-19 — Release the island after urgent notification previews

Closing the expanded island clears the active urgent preview while keeping its
unacknowledged history entry. Queued urgent previews time out after eight seconds
in the compact island when the pointer is away. Clicking a compact notification
opens history. `Osd.qml` handles preview dismissal and `IslandModel.js` sets its
duration. `AGENTS.md` now makes change records a completion requirement.

Installed with a shell restart and backup `backups/20261119-201318/`. The original
portal crash alert remains in Attention and the compact island is usable again.
Live notification checks covered normal expiry, critical dismissal, queued
expiry and retained history. Notification policy and model suites, Qt view and
QML parsing checks, and 17 Python checks passed.

The earlier layout test started a portal instance on its private D-Bus session.
Its exit backtrace matched the reported upstream portal teardown crash. The test
now disables service activation on that bus. Both layout appearances passed on
rerun with no new portal core dump. The desktop portal service stayed active.

## 2026-11-19 — Show the date in both island clock views

The compact clock and expanded header show the weekday, day, month, and time.
`clock-host/BarWidget.qml` defaults to the existing date-and-time preset.
`Osd.qml` uses the same fallback and reserves enough header width for the clock
label on narrow Music panels. Right-click still cycles through the clock presets.

Installed with a shell restart and backup `backups/20261119-200338/`. The desktop
uses `ddd d MMM h:mm AP` to preserve 12-hour time. The expanded label was
visually checked on eDP-2. The isolated layout regression passed in both
appearances, and the clock and island model suites, QML parsing, and 17 Python
checks passed. Agents occupied the live compact pill during verification.

## 2026-11-19 — Hide Globe and Weather on the island display

Globe and Weather collapse out of the bar on the output hosting an enabled
island. They return when the island is hidden or moves to another output.
`Osd.qml` shares the current output with the bindings in `bar-state/`.
`install.py` wraps the stock Omarchy widgets in user-owned plugins in their
existing bar positions, preserving their settings and panel routes.

Installed with a shell restart. Backup `backups/20261119-174828/` contains the
previous bar layout. `tests/live_bar_visibility.py` passed on eDP-2 and a
temporary Hyprland output, covering fixed placement, focus-follow, hiding and
restoring the island, and disconnect fallback. The display model and Python
regressions passed. All 12 native panel clicks passed across both outputs and
both appearances. Physical cable reconnection was outside this check.

## 2026-11-19 — Smooth compact content changes

`Osd.qml` uses one compact width animation across activities, keeping the
glass visible while content switches. `CompactMediaTitle.qml` centers lyrics
that fit the target width and starts the marquee only for text that exceeds
that width. This reduces the appearance of a sudden cut at the right edge.

Installed with a shell restart and backup `backups/20261119-163951/`.
The isolated desktop checks covered width changes within and between compact
activities in both appearances. Qt checks covered centered lyrics during
resizing and the marquee. The live sample stayed centered on HDMI-A-1.

## 2026-11-19 — Keep compact pill resizing centered

`Osd.qml` centers the compact pill using its current drawn width. When the
content needs more or less room, both edges move equally and the midpoint
stays fixed. The clock host reserves the target width so nearby bar widgets
settle once per change.

Installed with a shell restart. The original files are in
`backups/20261119-163048/`. The desktop regression uses an isolated Quickshell
with synthetic clock labels and checks intermediate widths in both island and
notch appearances. Shared Surface, compact lyric sizing, Island model, and
Python regression checks passed.

## 2026-11-19 — Slow and smooth Dynamic Island transitions

`HubSurface.qml` now eases into and out of a 360 ms expansion and 300 ms
collapse. Panel resizing and compact pill movement in `Osd.qml` take 280 ms.
Content fades follow the new timing, and interrupted transitions resume from
the current geometry. Keyboard navigation and reduced-motion paths stay instant.

Installed and restarted the shell with backup `backups/20261119-162029/`.
The installation used the desktop copies of `HardwareView.qml` and `i18n/en.json`
to preserve their differences from the workspace. Shared Surface and Settings
Qt checks, the Island model suite, and Python regressions passed. On HDMI-A-1,
both appearances passed monotonic motion, fixed Wayland bounds, hover, exit,
and click-through checks. Island expansion reached 90% in 303 ms, up from
159 ms. The island's reduced-motion preference settled both endpoints
immediately and was restored after verification.

## 2026-11-19 — Update the Dynamic Island Settings panel

The gear tab uses compact Appearance, Activities and Controls sections.
Manual ordering reveals Up and Down actions and keeps keyboard focus on the
moved activity. The panel uses one scroll area, shows the reduced-motion
preference as a switch and shows a fallback message for a disconnected saved
display. `SettingsView.qml`, `IslandButton.qml`, `Osd.qml` and `i18n/en.json`
implement the panel and labels.

Revision 36 is installed with a shell restart. The pre-update backup is
`backups/20261119-074030/`. Qt Settings, shared layout and Music checks passed,
along with the Island and display model checks and five Python installer and
shortcut checks. On eDP-2, pointer input verified Manual ordering, the reduced
motion switch and notch selection. Preferences were restored. Live captures
are `review-assets/settings-panel-live.png` and
`review-assets/settings-manual-order-live.png`. Live coverage used one monitor.

## 2026-11-18 — Make island interactions respond immediately

Category and utility selections switch on input. Pointer navigation gives the
incoming page a 160 ms opacity reveal while the header stays visible. Keyboard
and accessible navigation settle the panel immediately. Keyboard reordering
settles the compact geometry without pausing status and media motion. Dragged
pills release from their current position, and the click region follows the pill
during the drag. The existing position springs and fixed compositor allocation
are retained. `Osd.qml` and `HubSurface.qml` own these transitions.

The island and shell reduced-motion settings settle expanded lyrics and OSD
progress. `MusicView.qml` settles the active lyric, and `Osd.qml` interpolates
the progress fraction independently of its rendered width.

Installed with a shell restart and backup `backups/20261118-084712/`. All 58 Qt
layout, Agents and Music checks, three Node suites and the installer manifest
check passed. Live pointer and keyboard navigation, drag release, synthetic OSD
progress, hover, click-through and native header handoffs passed in both island
and notch appearances on eDP-2. Drag verification covered the current one-pill
layout. Live expanded lyric tracking and the shell-wide motion toggle were not
exercised during this pass.

## 2026-11-18 — Edit fan points on the chart

In Hardware → Fan curves, drag a point or select it and enter its exact
temperature and duty. Tab reaches all eight points, arrows fine-tune each
coordinate, and repeated clicks cycle through coincident points. Changes stay
in the selected fan/profile draft until Apply. The chart and its labels live
in `HardwareView.qml` and `i18n/en.json`. See `HARDWARE.md` for controls.

Installed with a shell restart and backup `backups/20261118-073339/`.
QML lint, hardware and installer regressions, and the live chart and transfer
checks passed. Island and notch captures and the 12-check report are in
`review-assets/hardware-fan-curve-*`. The live hardware test applied a point
change to an inactive CPU fan profile, verified exact ASUS readback, and
confirmed restoration of the original fan and lighting settings.

## 2026-11-16 — Replace the pulsing agent robot with the activity ring

`AgentIcon.qml` uses the same rotating ring as provider indicators for every
Working state, including thinking and unclassified activity. Shared drawing and
motion live in `AgentActivityRing.qml`; `AgentProviderIcon.qml` reuses it and
`install.py` installs it. Waiting/error/ready symbols remain. Hidden icons stop
and reset; reduced motion retains a static ring. `Osd.qml` diagnostics report
rotation for all working activity and no breathing animation.

Installed with shell restart; backup `backups/20261116-074142/`. All 19 Qt agent
checks, idle-clock/media-handoff Node checks and the installer manifest check
passed. Installed components match source. Two visually reviewed desktop frames
show the ring rotating without a robot: `review-assets/agent-ring-live-{1,2}.png`;
state evidence is `review-assets/agent-ring-verification.json`. Live captures
cover the current Working state in island appearance; other states, reduced
motion and hiding are covered by Qt tests.

## 2026-11-14 — Restore the island after monitor disconnection

The compositor could close the island's Wayland surface during output removal,
even though display selection had already fallen back to the laptop. New
`DisplayWindow.qml` reapplies the requested visibility after close/screen events
settle. `Osd.qml` and `PinnedPanel.qml` use it, preserving disabled/hidden state
and the saved display choice so reconnection returns to the preferred output.
`install.py` includes the shared window component.

Installed with shell restart; backup `backups/20261114-225940/`. Display model,
installer regression and QML parsing checks passed. The real Wayland regression
`python tests/display_runtime/run.py` passed two virtual output removal/recreation
cycles for both window roles, late-close recovery, and hidden/re-enabled state.
Test windows/output were removed and monitor focus restored. Production source
matches the installation; one visible island layer is present on eDP-2 while the
saved HDMI-A-1 preference remains intact. Evidence: `review-assets/display-recovery-verification.json`
and `display-recovery-live.png` (visually reviewed). Physical cable reconnection
was not performed.

## 2026-11-14 — Copy, paste and save fan curves

`HardwareView.qml` adds Copy, Paste, Save and Load saved below the fan selector.
`Hardware.py` exports versioned JSON preserving exact PWM and enabled state,
validates imports, and atomically saves one preset per fan/profile. Paste/load
populate only the selected draft and still require Apply curve. Invalid imports
preserve drafts; these actions never access ASUS. Copy detaches clipboard-owner
output so its lifetime cannot delay completion. `i18n/en.json` and `HARDWARE.md`
provide labels and usage/persistence details.

Installed with shell restart; final backup `backups/20261114-192953/`. All 15
hardware/installer unit checks and QML parsing passed. Real pointer/keyboard
checks in `tests/live_hardware_transfer.py` passed exact clipboard values,
save/load, paste into a different fan, invalid-input draft preservation and both
appearances. Captures were visually inspected. Clipboard, saved preset, style,
pointer and focus restored; panel collapsed and hardware unchanged. Evidence:
`review-assets/hardware-transfer-verification.json` and
`hardware-transfer-{island,notch}.png`. Save replaces one local preset per
selection; additional versions can be kept by copying JSON into separate files.

## 2026-11-14 — Return idle agent sessions to the clock

`IslandModel.js` admits only active work or attention to the compact activity
policy. `Osd.qml` filters idle sessions out of compact rows and provider icons,
retaining their details and capacity in the Agents panel. Ready, Inactive and
Interrupted sessions return to the clock even when followed or preferred;
Working, Waiting and Error still surface Agents with existing activity priority.

Installed with shell restart, backup `backups/20261114-125705/`. Five Node suites
passed, including the new lifecycle/follow/preference/indicator regression in
`test_agent_idle_clock.mjs`; all 36 agent/Codex Python checks passed. Live state
confirmed the idle session no longer occupied compact space. Installed QML was
also exercised in a separate temporary Quickshell with isolated state and
synthetic lifecycle transitions in both appearances. `tests/live_agent_idle.py`
records that check; evidence is `review-assets/idle-clock-verification.json` and
the visually inspected `idle-clock-SYNTHETIC-*.png` captures. The active production
conversation remained working during verification; no actual completion capture
was taken. The preview process was removed and the production island collapsed.

## 2026-11-14 — Use an icon for the Hardware tab

`Osd.qml` replaces the Hardware label with a chip icon in a 36 px tab, matching
the neighboring icon tabs. The translated accessible name and selected-tab
semantics remain; hover/focus exposes the Hardware tooltip. QML parsing and
real pointer activation passed in island and notch appearances. Both tab
captures were visually checked; the panel was collapsed and appearance, pointer
and display focus restored. Installed with shell restart and backup
`backups/20261114-080741/`. Evidence: `review-assets/hardware-icon-*.png` and
`review-assets/hardware-icon-verification.json`. No hardware settings were changed.

## 2026-11-14 — Update keyboard lighting live while editing

`HardwareView.qml` applies RGB sliders/number fields, effects, brightness and
speed automatically. An 80 ms throttle combines fast edits, serializes ASUS
writes and retains the newest values across older acknowledgements. Keyboard
controls remain enabled during writes so dragging keeps pointer capture. The
normal Apply button is replaced by a live-update note; errors expose Apply as a
retry. Fan curves still require manual Apply, and live RGB preserves fan drafts.
`i18n/en.json`, `HARDWARE.md` and `README.md` document the behavior.

Installed with `python -B install.py --restart-shell`; backup:
`backups/20261114-080132/`. Installed QML/bridge/catalog match the workspace.
QML parsing and all 10 hardware/installer unit checks passed. Updated
`tests/live_hardware.py` passed ASUS readback at multiple points during continuous
pointer movement, updates before release, uninterrupted slider capture, final
value retention, automatic RGB fields/brightness, fan-draft preservation, fan
write isolation and both appearances. Original hardware settings, pointer and
focus were restored and the island collapsed. Evidence:
`review-assets/hardware-verification.json` and `hardware-*-live.png`.
The existing bridge still saves a before snapshot for each applied write;
actual update latency depends on asusd. No thermal load testing was performed.

## 2026-11-13 — Add independent hardware controls to the island

Revision 35 adds a permanent Hardware tab with graphical keyboard RGB controls
and separate, manually editable fan curves. `HardwareView.qml` provides RGB
channels, supported effects, brightness/speed, eight temperature/duty points,
profile/fan selection, a curve graph, custom enable and selected-fan BIOS restore.
Changes require Apply. Applying either feature preserves the other feature's
unsaved draft. Sensor refreshes do not disable editing controls.

`Hardware.py` targets this GA403UV's built-in 19b6 keyboard and exactly one
selected profile/fan through ASUS D-Bus. It validates requests, saves a before
snapshot and verifies writes by reading them back. Fan response remains managed
by ASUS firmware. `Osd.qml`, `install.py` and `i18n/en.json` integrate/install the
tab; `HARDWARE.md` documents use and limits. ROG Control Center 6.5.0 was also
installed as an optional standalone interface; the island uses D-Bus directly.

Installed with `python install.py --restart-shell`; final backup:
`backups/20261113-233002/`. All 10 hardware/installer unit checks and island model
checks passed. Real Wayland pointer/keyboard tests passed RGB and fan draft/apply
isolation, cross-feature draft retention in both directions, exact curve
persistence, custom enable/BIOS restore, all three fan editors, and island/notch
appearances on eDP-2. Original hardware settings were restored and the island
left collapsed. See `review-assets/hardware-verification.json` and the three
`hardware-*-live.png` captures. A separate visual review found the draft-retention
issue above; the fix passed both live regressions. No heat-load test or physical
fan-response measurement was performed; the bridge targets this laptop's USB ID.

## 2026-11-13 — Restore compact hover and transparent-area input

`Osd.qml` now expresses each compact pill's input region in window coordinates,
including the compact container's position. Inactive regions have zero size,
pill gaps remain outside the mask, and the expanded region follows its actual
window-relative bounds. This removes dependence on nested `Region.item`
placement. Panel handoff suppression also expires after 400 ms, so it cannot
leave future hover previews disabled.

Installed with `python install.py --restart-shell`; backup:
`backups/20261113-225703/`. The live bar-control regression now uses real pointer
hover instead of opening the island through IPC. All 18 hover + header-click
cases passed on HDMI-A-1, eDP-2 and DP-3 in both appearances, including native
popup output assertions. `tests/live_input.py` also passed actual hover entry,
exit collapse without focus capture, and six clear-area clicks received by a
disposable window below the island on HDMI-A-1. The probe was removed and pointer,
focus, appearance and display preference restored; island left collapsed.
Evidence: `review-assets/island-input-verification.json` and the updated
`bar-controls-display-verification.json`. All 11 shared-surface QML checks and
the island model suite passed. The first offscreen QML attempt hit the GTK
platform theme; rerunning without that theme passed. No media commands were sent.

## 2026-11-13 — Open island bar panels on the clicked display

`Osd.qml` now opens calendar, world-clock and weather through Omarchy's shell
router instead of each widget's global IPC target. The global target selected
the first registered output instance, causing clicks on HDMI-A-1 to open panels
on the laptop. Shell routing selects the live widget on the clicked/focused
output; the calendar uses its installed `d-flint.island-clock` plugin ID.
The native shell's focused-output policy also applies to keyboard activation.

Installed with `python install.py --restart-shell`; final backup:
`backups/20261113-225120/`. QML parsing, display/island model suites and installer
manifest checks passed. `tests/live_bar_controls.py` opens the island through
IPC, then clicks each header control with a virtual pointer and asserts the
actual `omarchy-keyboard-panel` compositor output. All 18 cases passed across
HDMI-A-1, eDP-2 and DP-3 in island and notch styles. Evidence:
`review-assets/bar-controls-display-verification.json`. Display preference,
appearance, pointer and focus were restored; playback preserved and island
collapsed. The earlier control checks verified opening, but missed output
identity; the new regression explicitly checks it.

## 2026-11-13 — Restore covered bar controls inside the island

`Osd.qml` adds calendar, world-clock and weather controls to the expanded header.
They open the existing Omarchy panels and collapse the island immediately,
releasing overlay input and keyboard focus. The header clock also forwards
right-click format cycling and middle-click timezone selection. Compact clock
clicks use the same panel handoff; hover expansion and the compact layout remain.
Accessible action labels are in `i18n/en.json`.

Installed with `python install.py --restart-shell`; final backup:
`backups/20261113-224115/`. QML parsing, island/clock model suites and installer
manifest checks passed. Real virtual-pointer clicks opened all three native
panels in both island and notch appearances, with no island re-expansion while
the native panel was open. Header captures were visually reviewed:
`review-assets/bar-controls-island.png` and `bar-controls-notch.png`.
`review-assets/bar-controls-verification.json` records the six click checks,
focus release, restored appearance and preserved playback. Left the island
collapsed. Right/middle clicks and keyboard activation were not separately
exercised; they use the existing clock IPC, timezone command and button handlers.

## 2026-11-13 — Show remaining quota consistently

`IslandModel.js`, `AgentView.qml` and `Osd.qml` now present remaining percentages
and meter fill throughout the overview, detail and compact status. Prefer an
explicit remaining value, otherwise subtract reported usage from 100. Raw reports
are preserved; missing/expired readings do not become invented percentages.
`DESIGN.md` records the new convention. Installed with shell restart using
`python install.py --restart-shell` (backup `backups/20261113-222816/`). All 19
Agents QML tests, the new quota conversion suite, and the capacity, island and
music/agent handoff model suites passed. Inspected live screenshot:
`review-assets/quota-remaining-live.png`; both providers show remaining capacity.
Playback was preserved and the panel left collapsed.

## 2026-11-13 — Keep music visible alongside agent activity

`IslandModel.js` lowers ordinary Agents recency during playback, allowing the
existing music-pill provider logo and working indicator to remain visible.
Completion keeps the media player visible. Attention states, explicit Agents
preference, notifications, OSD and timer priority retain their existing behavior.
Installed with `python install.py --restart-shell`; backup:
`backups/20261113-220522/`. Live IPC and an inspected cropped screenshot confirm
music and Codex working together (`review-assets/media-agent-handoff-live.png`).
`test_media_agent_handoff.mjs` covers work, completion, offline and interrupted
states, indicator width, attention and priority exceptions. It and the island,
indicator and capacity model suites passed, plus all 41 agent/Codex/lyrics Python
tests. Completion was verified by model regression; this active conversation
was still working during the live capture. Playback was left unchanged.

## 2026-11-13 — Discover running Codex sessions

`CodexStatus.py` and `AgentStatus.py` discover session logs held open by live
local Codex processes, without scanning saved history. Completed subagents and
the internal guardian are excluded, while working and attention states remain
visible. Installed with `python install.py` (backup `backups/20261113-075724/`)
and restarted the shell. Live IPC showed one agent, `Codex · Working`, for the
current conversation. All 41 agent, Codex and lyrics tests and the island model
tests passed. Discovery requires access to `/proc` and the standard
`~/.codex/sessions` directory; manually followed offline sessions remain visible.

## 2026-11-13 — Stop showing closed Codex sessions as ready

`CodexStatus.py` and `AgentStatus.py` now report the bound Codex session offline
when no local Codex process holds its exact log open, allowing the clock to
return. The check uses Linux `/proc` and depends on access to the process file
descriptors. A manually followed offline session still appears as Unavailable.
Installed with `python install.py` (backup `backups/20261113-075326/`) and
restarted the shell. The live island reported the bound session offline, zero
agents and the clock; the check also recognized the current live Codex log.
All 37 agent, Codex and lyrics Python tests and the island model tests passed.
The existing binding still follows only its specified conversation.

## 2026-11-12 — Remove island glass highlight

- Replaced the compact and expanded surface gradients with a uniform translucent dark tint and removed the inner highlight in `Osd.qml`; compositor blur remains scoped to the island.
- Installed with `python install.py` and restarted the shell. `node tests/unit/node/test_island_model.mjs` and `git diff --check` passed. Live visual inspection and compositor blur verification remain outstanding.

# Change log

Record user-visible changes here when they are implemented. Include the relevant
files, installation state, verification performed, and any known limitations.
Keep older entries as history; update `HANDOFF.md` when current guidance changes.

## 2026-11-12 — Match activity tab button sizes

The Music, Agents and active Timer tabs in `Osd.qml` now use the same 36×32
icon-button dimensions as the notification and settings controls. Installed with
`python install.py` (backup `backups/20261112-214219/`) and restarted the shell.
`node tests/unit/node/test_island_model.mjs` passed. The rendered panel was not independently
captured or visually inspected after installation.

## 2026-11-12 — Follow the current Codex conversation

`codex-session.json` now points to the current conversation instead of the
previous session, which was reporting Ready while this one was working. Installed
with `python install.py --restart-shell` (backup `backups/20261112-212348/`).
Live island state showed music playing, Codex working and `codex` in the music
pill's provider list. The binding follows one exact conversation and needs
updating when switching sessions; visual rendering was not independently captured.

## 2026-11-12 — Verify lyric and OSD fixes

`Lyrics.py` skips invalid, non-finite, negative or boolean candidate durations
when matching a recording. `Osd.qml` pauses OSD expiry while settings are open
and resumes it on close. Installed with `python install.py` (backup
`backups/20261112-210546/`) and restarted the shell. Installed sources match;
nine lyric tests and `tests/live_osd.py` passed, including settings pause,
replacement and expiry. Physical hardware transitions remain untested.

## 2026-11-12 — Synchronize notification quiet state

`Notifications.qml` informs `Osd.qml` when DND changes; the island relies on
the daemon's delivery decision, including allowed critical exceptions. This
fixes previews remaining suppressed after DND is turned off. Installed with
`python install.py` (backup `backups/20261112-172624/`) and restarted the shell.
Python, JavaScript and QML parser checks passed. Live tests passed for normal
suppression, the daemon-approved critical exception and previews after DND;
temporary notifications were dismissed and the original DND state restored.

## 2026-11-12 — Recognize the existing Lua shortcut

`ConfigureShortcut.py` recognizes the island's existing Hyprland Lua binding
when the single live binding matches the exact saved island binding and its
description. It still rejects duplicate and conflicting bindings. Shortcut
unit tests passed, including Lua and duplicate cases. Installed with
`python install.py` (backup `backups/20261112-172011/`) and restarted the
shell. Reselecting the current shortcut succeeded without changing the user
bindings file. A synthetic keypress did not trigger the binding, so physical
keyboard activation remains unverified.

## 2026-11-12 — Handle malformed OSD maximum

`OsdModel.js` falls back to a maximum of 100 for an invalid maximum, avoiding
NaN percentages. `install.py` now includes and backs up the imported model.
The OSD model regressions, JavaScript suites and installer import-manifest
check passed. Installed with `python install.py` (backup
`backups/20261112-171611/`) and restarted the shell. Live synthetic volume
and brightness OSD previews, including an invalid maximum and expiry, passed
without changing actual audio or display brightness.

## 2026-11-12 — Fix active notification acknowledgement

`NotificationView.qml` retains the hub and notice identity before updating the
notification list, whose update can destroy the clicked delegate synchronously.
Acknowledging an active notice now also clears its transient presentation.
The Qt notification interaction tests cover filtering, mark-all, opening and
acknowledging full and compact notices; all five cases passed. The JavaScript
island model suite and live panel smoke check passed. Installed with
`python install.py` (backup `backups/20261112-165925/`) and restarted the shell;
the installed view matches the source. The acknowledgement was exercised with
a test hub, not a real daemon notification. The broader feature audit continues.

## 2026-11-12 — Bind the current Codex session

Updated `codex-session.json` to this conversation's rollout. Installed with
`python install.py` (backup `backups/20261112-165010/`) and restarted the shell.
Live state reports Codex working and includes its logo beside music. The agents
pill is in overflow at the current compact width. The binding follows this exact
conversation and must be updated when switching to another Codex session.

## 2026-11-12 — Use icons for expanded activity tabs

`Osd.qml` shows music, agent and timer icons in the expanded activity tabs,
retaining accessible names, keyboard navigation and the agent attention marker.
Installed with `python install.py` (backup `backups/20261112-164842/`) and
restarted the shell. The model test currently fails on an unrelated notification
priority expectation; the changed controls have not been visually verified.

## 2026-11-12 — Show only working agents beside music

`Osd.qml` filters music-pill logos to providers with a working session. The
local Codex binding was updated to the current conversation; the old binding
followed an interrupted session. Nine Codex status tests passed. Installed with
`python install.py` (backup `backups/20261112-160527/`) and restarted the shell.
Live state showed one Codex logo for a working session and excluded a ready
Antigravity session. The indicator clearing after this turn was not observed.
The binding follows this exact conversation and must be updated for another.

## 2026-11-12 — Show connected agent logos beside music

`Osd.qml` includes all non-offline agent providers beside the music pill,
including ready and interrupted sessions; the activity ring still runs only
while working. The 18 agent Qt tests passed. Installed with `python install.py`
(backup `backups/20261112-160326/`) and restarted the shell. Live state showed
the music pill selecting Antigravity and Codex; appearance was not separately
captured.

## 2026-11-12 — Match Liner video titles

`Lyrics.py` removes recognized descriptive pipe suffixes such as “Low Bass
Singer Cover” before searching, retaining exact artist and duration checks.
All five lyric unit tests passed. The actual Liner track “Sixteen Tons” by Geoff
Castellucci matched 46 synced lines from LRCLIB; after installation and a shell
restart, the running island reported those lyrics ready and active. Backup:
`backups/20261112-160048/`. Other title formats and tracks without matching
synced lyrics can still remain unavailable.

## 2026-11-12 — Increase lyric lead to 350 ms

`MusicModel.js` selects synced lyrics 350 ms before their timestamps. The
lyric model tests passed. Installed with `python install.py` (backup
`backups/20261112-155656/`) and restarted the shell. Player position accuracy
and the 50 ms refresh interval affect perceived timing.

## 2026-11-12 — Increase lyric lead to 300 ms

`MusicModel.js` selects synced lyrics 300 ms before their timestamps. The
lyric model tests passed. Installed with `python install.py` (backup
`backups/20261112-155512/`) and restarted the shell. Player position accuracy
and the 50 ms refresh interval affect perceived timing.

## 2026-11-12 — Increase lyric lead

`MusicModel.js` now selects synced lines 250 ms ahead of their timestamps.
The lyric model tests passed. Installed with `python install.py` (backup
`backups/20261112-155315/`) and restarted the shell. Player position accuracy
and the 50 ms refresh interval still affect perceived timing.

## 2026-11-12 — Keep compact lyric through gaps

`MusicModel.js` and `Osd.qml` keep the last nonblank lyric in the compact pill
during timed instrumental gaps. Before the first lyric or without lyrics, the
track title remains the fallback. The lyric model checks and all 27 music Qt
tests passed. Installed with `python install.py` (backup
`backups/20261112-155112/`) and restarted the shell; a live instrumental gap was
not separately observed.

## 2026-11-12 — Earlier synced lyrics

`MusicModel.js` selects synced lyric lines 200 ms before their timestamps;
`Osd.qml` refreshes playback position every 50 ms while playing. The timing
boundary and seek model tests pass (`node tests/unit/node/test_music_model.mjs`). Installed with
`python install.py` (backup `backups/20261112-154821/`) and restarted the shell.
Actual display timing remains subject to polling and player position accuracy.

## 2026-11-12 — Restore playing media after shell restart

`Osd.qml` no longer treats the first arriving agent snapshot as newer activity
when media is already playing. Later agent changes still update activity
recency. Installed with `python install.py` (backup `backups/20261112-154604/`)
and restarted the shell. Live island state showed music playing and selected
after agent sessions loaded, without changing playback. The first agent snapshot
while music is playing is treated as startup state even if it arrives later.

## 2026-11-12 — Compact audio visualizer placement

Moved the five audio bars to the left of the artwork and enlarged them in
`Osd.qml`, adjusting compact width allocation to fit. Installed with
`python install.py`; backup: `backups/20261112-154153/`. The music Qt suite
passed 27 tests and `git diff --check` passed. The installer reported a playing
media session after reload; the live appearance and audio response were not
visually verified.

## 2026-11-12 — Agents and compact media refinement

**Installed:** Changes below were installed with `python install.py`; the latest
installation backup is `backups/20261112-153420/`. Installation rescans the
plugin and collapses the island. The shell was also restarted earlier in this
session. These changes are present in the working tree and were not committed.

**Agents overview:** `AgentView.qml` shows at most one five-hour and one weekly
usage window per provider, with the reported percentage, a matching bar, and a
relative reset time. `IslandModel.js` selects named windows such as `3p-5h` and
`3p-weekly`, preferring the most recently observed candidate; unspecified windows
are not guessed. This can select one of several named buckets for a provider, so
the overview does not represent all model-specific quotas. Expired readings show
that an update is awaited. Session rows use provider logos and status icons;
working status animates when motion is enabled. Missing action text and the
disconnected count are omitted from the overview; session inspection remains.

**Sizing:** `Osd.qml` sizes the fixed transparent Wayland surface to the display
and lets the visible panel grow with its content up to the screen boundary.
`AgentView.qml` shares its bounded list space between capacity and sessions,
which remain scrollable when necessary. Width follows category-specific content
rules; it is not an unrestricted measurement of every child.

**Compact Agents:** `Osd.qml` shows up to three session logo/status pairs,
separated by `|`, followed by an overflow count when needed. A current five-hour
usage percentage appears between each logo and status. If only remaining
percentage is reported, the display calculates usage as `100 - remaining`;
expired or unavailable values are omitted. Provider-level usage is shared among
that provider's displayed sessions.

**Compact media:** A divider separates the player from agent indicators. Only
providers with a `working` session appear beside media. `AudioLevels.py` samples
the default output monitor using `pactl` and `parec` and calculates five
frequency-band levels locally; `Osd.qml` displays them as five bars. The helper
runs only while media is playing, the compact player is visible, and motion is
enabled; it stops on collapse into another view, pause, or reduced motion. It
monitors the default output, which may include other applications and may not be
the player's actual output if the player is routed elsewhere. The installer now
copies and backs up the helper.

**Verification:** The Agents Qt suite passed 18 tests, the shared-surface Qt
suite passed 11 tests, and the music Qt suite passed 27 tests at the relevant
stages. Python compilation of `AudioLevels.py` and `install.py` passed, as did
`git diff --check` for the edited files. The broader `node tests/unit/node/test_island_model.mjs`
run failed on an existing notification-priority assertion (`important` versus
`action`), after the new window-selection assertions passed. Live visual checks
of the later sizing, compact indicators, and audio response were not completed;
the sandbox could not connect to the desktop audio server. Verify on the live
desktop, including playback, output changes, pause, reduced motion and clipping.
## 2026-11-14 — Enlarge navigation icons

`Osd.qml` increases the expanded activity, Hardware, notification and settings
icons from 10 to 16 px while retaining the existing button dimensions. The
island model checks passed and `git diff --check` reported no whitespace errors.
Installed with shell restart; backup `backups/20261114-083209/`. A desktop
capture confirmed all four visible icons render larger without clipping; the
island was collapsed afterward. The installer also deployed existing workspace
changes at the user's request.
## 2026-11-14 — Center navigation icons

`Osd.qml` offsets the navigation glyphs to visually center them and places the
agent attention dot independently so it does not move the icon. Installed with
shell restart; backup `backups/20261114-134433/`. A live desktop capture was
visually checked with music, agents, hardware, notifications and settings tabs;
the island was collapsed afterward. The attention-dot state was not exercised.

