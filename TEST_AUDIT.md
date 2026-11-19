# Dynamic Island test audit — 2026-11-12

This is a working coverage map, not a completion claim. Live results below are
for the installed desktop at the time of the check; automated fixtures do not
prove integration with every real player, provider or hardware configuration.
The desktop is currently locked. The pending OSD and lyric fixes are not both
installed and verified; see `memory/HANDOFF.md` and `memory/CHANGELOG.md`.

| Feature | Evidence obtained | Still to verify or limit |
| --- | --- | --- |
| Shell surface, appearance, placement, reduced motion | `tests/layout/tst_surface.qml`, `tests/live_settings.py`, `tests/live_display.py`; live follow/fixed display and both styles | Current full compositor geometry and hit testing across motion and input paths; physical disconnect/reconnect |
| Global hide/show shortcut | `tests/unit/python/test_shortcut.py`; installed configurator reselects its existing binding; direct IPC toggles visibility | Virtual shortcut input did not trigger the binding; physical key activation remains unverified |
| Clock and calendar | `tests/unit/node/test_clock_model.mjs` in four time zones; `tests/live_calendar.py` opens/closes the actual calendar layer | Physical clock click, format cycling, timezone picker and calendar navigation on current installation |
| OSD events | `tests/unit/node/test_osd_model.mjs`; live volume/brightness preview and malformed maximum | Settings-pause regression reproduced before fix; restart and `tests/live_osd.py` are pending. Real hardware power/battery transitions untested |
| Music controls and lyrics | `tests/music/tst_music.qml`, `tests/unit/node/test_music_model.mjs`, `tests/unit/python/test_lyrics.py`, `tests/unit/python/test_lyrics_robustness.py`; `tests/mpris_runtime/run.py` verifies real Quickshell transport over a private D-Bus player | MusicView uses a fake player in its UI tests; full UI-to-D-Bus integration, real-player reconnect and routing are unverified. Lyric robustness fix is source-only |
| Audio visualizer | `tests/unit/python/test_audio_levels.py`, `tests/live_audio.py`; live nonzero changing samples and stop on hidden/reduced motion | Pause and default-output change were not exercised on live playback; default sink is sampled at helper startup |
| Agent status and capacity | `tests/unit/python/test_agent_status.py`, `tests/unit/python/test_codex_status.py`, `tests/unit/node/test_harnesses.mjs`, `tests/unit/node/test_agent_capacity.mjs`, `tests/agents/`; historical native OpenCode check | Current real sessions for each provider and all lifecycle states are not available; Antigravity hook payload tests are simulated |
| Notification history and priority | `tests/unit/node/test_notification_queue.mjs`, `tests/notifications/`, `tests/notification_policy.mjs`; real transient delivery, expiry and critical acknowledgement | Real concurrent/preemption and every history action need further coverage; installed daemon modules are external to repository |
| DND | `tests/live_dnd.py` checks suppression, allowed critical exception and previews after DND | DND tested with temporary notices; not all service-specific sender and code cases were exercised live |
| Timer | `tests/timer/`, `tests/timer_runtime/`, `tests/live_timer_compact.py`; live setup, pause/resume/cancel, real isolated persistence/dispatch and storage failure | Real suspend, system clock changes and physical screen-reader flow untested |
| Pinned Agents panel | `tests/live_pin.py`, `tests/live_pin_geometry.py` cover pin, pointer move/resize, docking, keyboard move/resize and display selection | Physical monitor disconnect/reconnect, touch input and full focus traversal remain unverified |
| Installer and shortcuts | `tests/unit/python/test_install_manifest.py`, `tests/unit/python/test_shortcut.py`, `tests/unit/node/test_harnesses.mjs`; real installer and backups | Installer rollback on real failure and live shortcut capture remain unverified |

The current `PinnedPanel.qml` only displays an independently pinned Agents
panel; historical README text about pinning Music describes an earlier preview
and should not be used as evidence that Music can currently be pinned.

## Pending work after unlock

1. Install pending OSD and lyric source changes, restart with
   `omarchy restart shell`, and run `python tests/live_osd.py`.
2. Rerun lyric regressions and verify the installed files match the sources.
3. Update the change records and commit only the relevant hunks, preserving the
   pre-existing uncommitted workspace changes.
4. Continue closing the remaining coverage gaps above; do not infer success from
   a unit test where the requirement is a live integration behavior.
