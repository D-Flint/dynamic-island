## Hover oscillation fix — revision 26, 10 November 2026

User reported repeated expansion/collapse while hovering revision 25. Compact
and expanded HoverHandlers now share occupancy; collapse rechecks both handlers
before closing. Per-pill exit no longer schedules collapse during the handoff.
The expanded hover geometry contains the original trigger footprint throughout
the morph, so recentering an outer pill cannot move it away from the pointer.
Revision 26 installed with the reversible installer. No tests, runtime scenarios,
or verification loops were run. User feedback on the live behavior is pending.

## Latest design feedback — 10 November 2026, revision 25

The user found the island too large and asked about hover expansion. This feedback
supersedes the earlier click-only interaction and compact size targets.
Installed preview: 44px compact pills; Music 220px, Agents 240px, utilities 32px.
Two activities fit in approximately 542px. Expanded Music is 410px wide, Agents
440px, both capped at 420px tall with scrollable content. Activity hover opens
after 180ms without taking keyboard focus; leaving collapses after 280ms. Click
retains a focused view; explicit pinning remains available. Desktop was left
collapsed with preview pins already disabled in the existing preferences.
Capture: `review-assets/compact-hover-preview.png`. Backup: `backups/20261110-072416/`.
No tests, runtime scenarios, or verification loops were run. Installer loaded
revision 25 and a compact screenshot was captured. Detailed verification remains
deferred pending design approval.

# Desktop Dynamic Island — sequential sessions

Authoritative scope: [design spec](../desktop_dynamic_island_design_spec.md).
**Current status, 10 November 2026: Sessions 5 and 6 are design-preview-ready. Source and installed revision 24 includes Timer. Session 6 has stopped for user design feedback; no successor was created. The no-testing instruction below remains in force. Session 7 requires design approval and an explicit request for detailed work.**
User instruction: **one implementation per session; when it is complete, start the next implementation in a new session.** Do not combine the stages below into one session. Preserve the full specification across the handoffs.

## Current user priority — design review first

Latest user steering (9 November 2026): **“Just get it done. I haven't even decide if i like the design or not. If I like the design then i'll do the test and getting into the detail.”**

This overrides the testing-before-handoff requirements below for the remaining design-preview work. Finish the complete visual experience promptly so the user can decide whether they like it. **Do not run detailed regression suites, expand tests, harden integrations, or do review/polish loops before that feedback.** Use only minimal QML load/render checks needed to avoid a broken preview. Keep existing real data and display unavailable values honestly.

**User reinforcement: “don't forget to tell the agents to not do the testing.” NO test runs, new tests, runtime test scenarios or verification/review loops in the remaining preview sessions. Build, install, launch and capture the design only; fix a load failure as needed to make the preview visible. Do not claim it is tested. Propagate this exact instruction in every successor prompt.**

The one-implementation-per-session instruction remains: finish visual Agents, then Notifications, independent pinned panels, and Timer in separate sequential sessions. Propagate this priority to every successor prompt. Record each as **design preview ready; detailed verification deferred**, not fully verified. After all visual stages are present, show the complete design and wait for user feedback. **Do not start Session 7's detailed acceptance audit until the user approves the design and requests that work.** The overall specification is not proven complete by a visual preview.

## Session 1 — Music player

Status: implemented and installed, UI revision **17**, 9 November 2026. Final review disposition: **ship this music increment**. The reviewer scored all three original findings resolved (timed lyric scroll, missing-position messaging, accessibility semantics); this is not a whole-product completion claim.

- `MusicView.qml` owns the expanded music view; `IslandButton.qml` is its keyboard-accessible control.
- Compact music: 280 × 58 px, 42 px artwork, title/artist, direct play/pause, honest playback progress. Shared compact height is now 58 px so neighboring pills align.
- Expanded music: 450 px wide, 380–460 px tall, 120 px artwork, wrapped title/artist, position/duration, pointer and five-second keyboard seeking, previous/play-pause/next. Shuffle and three-state repeat appear only when MPRIS reports support. No frequency visualization is claimed.
- Synchronized lyrics: current line plus dimmed neighbors in a timed scrolling list with reduced-motion support, position updates including backward seeks and instrumental gaps, unavailable/loading state, saved visibility preference. Existing bounded LRCLIB integration is retained; no new lyric licensing claim is made.
- The music surface uses near-black/graphite and coral; host content scrolls when necessary. Shared-layout animation is still Session 2's work.
- All dynamic text remains plain text; local artwork only. Polling refreshes both position and length and handles player replacement.

Verification:

```bash
node tests/unit/node/test_music_model.mjs
node tests/unit/node/test_island_model.mjs
node tests/unit/node/test_display.mjs
python tools/check.py python test_lyrics test_codex_status test_agent_status
QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/python tools/check.py qml music
python tools/verify_music.py
```

Python: 21 passed. Qt Quick: 10 passed (including setup/cleanup). JavaScript checks passed. Qt tests use an isolated player object and test-only shell typography / MPRIS loop enums because the installed service plugin is linked into Quickshell; the live check uses the actual shell. Playback was not changed by the live check.

Live evidence: `review-assets/music-session-verification.json` and `music-session-{compact,expanded,notch}.png`. The actual player supported seeking but did not expose shuffle/repeat and had no timed lyrics. `music-session-fixture.png` separately shows explicitly synthetic lyrics, fallback artwork and supported controls. Latest successful installation backup: `backups/20261109-190710/`. A prior hot reload produced duplicate IPC registrations; `python install.py --restart-shell` loaded the revision cleanly.

Existing `PRODUCT.md`, `DESIGN.md`, README descriptions and old live verifiers describe the earlier single capsule. Treat the final design specification and current source as authoritative. Their drift is pre-existing; do not interpret their legacy hover/pin/tab behavior as the requested final state.

## Session 2 — Shared layout, navigation and motion

Status: **complete and installed**, UI revision **18**, 9 November 2026. Implemented in separate Codex session **Dynamic Island — shared layout and motion**, thread `01a1c035-9334-7c22-bcc2-756f1d81d9b4`. Covers spec sections 2–3, 6, 8–10 for the unpinned hub only.

- `IslandModel.js` now budgets the whole compact cluster, including persistent bell/settings utilities. Music + Agents uses 690 px (280 + 320 px rich pills); below 630 px available width it shows one rich pill plus actual hidden-category choices in `+N`. Agent multiplicity remains one category. Attention, preference, meaningful activity recency and explicit order determine relevance; heartbeats do not update recency.
- Saved settings: left/center/right placement, 360/500/700 px compact presets (IPC clamps 320–700), preferred category, category order, automatic order, and reduced motion. Drag a pill horizontally to reorder; Alt+Left/Right and settings buttons provide keyboard alternatives. Preferred activity also controls shortcut opening when available. Background changes retain the expanded category.
- Click expands; hover emphasizes. Hover exit no longer closes clicked panels. Escape and compositor outside clicks collapse unpinned panels. A focus prime followed by `HyprlandFocusGrab` handles real cross-output dismissal without full-screen dismissal masks. Masks include painted pill/panel regions; gaps and transparent margins remain outside the input region.
- Only Music/Agents are current activity tabs. Bell always opens history, including with zero unread items; settings is a separate utility. Neither changes the stored activity selection. There is no inactive Timer view; real Timer integration is Session 6.
- `HubSurface.qml` spring-resizes the same scene-graph surface; the Wayland window stays fixed across transitions. Compact identity, music art/title continuity, content fading, rapid reversal, and category size changes are implemented. Springs use `spring: 4.5`, `damping: 0.32`, with clamped screen placement. Content reveals after 100 ms with 80/160 ms outgoing/incoming fades. Keyboard and reduced-motion paths change geometry immediately. Global Omarchy reduced motion is respected.
- The hub sits **32 px below the top edge on this desktop**, beneath the reserved 24 px bar plus 8 px gap. `clock-host/BarWidget.qml` restores its real calendar label and natural width instead of reserving an invisible 380 px slot. Clock text remains in the expanded hub. Rounded and square-top appearances both remain, positioned beneath the bar to keep OS controls accessible.
- `ConfigureShortcut.py` changes only the owned island line in `~/.config/hypr/bindings.lua`, backs it up, rejects conflicting live bindings, validates reload, and rolls back on failure. Settings offer Super+Alt+I, Super+Ctrl+I, and Off. Defaults and unrelated bindings were restored after the live test.
- Category arrows move both selection and focus; focus rings remain visible. Settings automatically scroll focused controls into view. `IslandButton.qml` adds only the shared focus-scroll hook; music playback behavior and `MusicView.qml` / `MusicModel.js` remain unchanged from Session 1.

Verification completed:

```bash
node tests/unit/node/test_island_model.mjs
node tests/unit/node/test_music_model.mjs
node tests/unit/node/test_display.mjs
node tests/unit/node/test_harnesses.mjs
python tools/check.py python test_shortcut test_lyrics test_codex_status test_agent_status
QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/qmltestrunner -input tests/layout
QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/python tools/check.py qml music
python tools/verify_layout.py
python tools/verify_music.py
```

Python: **24 passed**. Qt Quick: **15 passed** including setup/cleanup (5 layout, 10 music). All JavaScript checks passed, including 4 harness lifecycle cases. QML parser passed. No island QML/runtime-focus warnings appeared in the final shell log; pre-existing multi-monitor IPC/icon warnings remain outside this increment.

Live evidence: `review-assets/layout-session-verification.json` and `layout-session-{compact,music,agents,narrow,overflow,reordered,bell,keyboard,reduced-motion,settings,settings-keyboard,notch}.png`, plus one capture per connected display. Inspected the screenshots. The live suite uses a temporary test-only virtual Wayland pointer built from `tests/layout/pointer.c` and the official protocol XML; direct compositor synthetic application events cannot prove outside-click grabs. Tested real pointer clicks, drag reorder, Tab/Enter, repeated Left/Right selection, Escape, shortcut disable/restore, reduced motion, rapid reversal and fixed layer geometry. Also manually verified Tab traversal scrolls the focused eDP-2 setting into view, with screenshot evidence.

Displays verified: eDP-2 **1440 px logical**, portrait DP-3 **1080 px**, HDMI-A-1 **2560 px**; left/center/right placement stays in bounds. Narrow mode was exercised at a saved 360 px budget. Mode, scale and rotation were not changed. Existing display/disconnect model regression tests passed. No media transport or notification delivery commands were issued; DND, saved preferences, pointer, monitor focus and shortcut were restored. Final state: island appearance, HDMI-A-1, center, 700 px budget, **collapsed and unpinned**.

Final successful installation backup: `backups/20261109-192454/`. The first Session 2 install backup, `backups/20261109-191525/`, contains the revision 17 installed files for returning to Session 1. Initial source snapshots are in `review-assets/session2-baseline/`. `verify_music.py` now waits for spring settling/focus acquisition and accepts revision >=17; its existing music verification images/JSON were refreshed at revision 18. The synthetic music fixture and all Session 1 capabilities remain covered.

Remaining scope is unchanged: the Agents view still includes disconnected snapshots and legacy quota labeling; notification forwarding/history/priority policy still needs Session 4; the existing single boolean pin is not Session 5's independent panels; Timer is not implemented. Legacy descriptions and whole-product acceptance remain Session 7 work. Do not claim full-product completion.

## Session 3 — Agents and truthful telemetry

Started in separate Codex session **Dynamic Island - Agents and truthful telemetry**, thread `01a1c048-773e-7d81-86a9-7cd8bc6f61e6`, after Session 2 was completed. Session 2 now coordinates only; do not implement concurrently.

Cover section 5 and agent aspects of 6/11. Consolidate live agent counts (disconnected historical snapshots currently inflate counts), stable individual selection, exact missing-session behavior, state icon motion, actionable badge, current action, model/project/tool context when actually reported, recent state timeline, source-labelled separate 5-hour and other limits. Never default an unspecified quota window to five hours or fabricate progress. Extend the bounded bridge only with sanitized opt-in metadata. Controls appear only for actual supported actions. Existing source merely shows phase/title and a basic quota object; do not mistake that for a finished agent panel. Add malformed/expiry/lifecycle coverage.

Status: **design preview ready and installed**, UI revision **19**, 9 November 2026.
Latest user priority above supersedes detailed verification before handoff.

- `AgentView.qml` replaces the legacy inline list/detail; `AgentIcon.qml` provides stationary idle, breathing thinking, rotating executing, amber waiting, settled success check and error states. Compact pill adds action, live count, attention badge and an explicitly reported 5-hour gauge.
- Live counts exclude disconnected/expired snapshots and duplicate identities. Exact selected identities stay selected through changes and show unavailable when missing, without substituting another session. The list and detail use keyboard-accessible controls.
- `AgentStatus.py` accepts bounded opt-in `--metadata-json` display labels and attributed limits. It discards unknown payload fields and execution commands. Existing adapters remain lifecycle-only. Context and quota disappear on disconnection. Follower holds at most 12 recent observed state/action entries per bounded session set; it is not a complete provider log. No unsupported workspace/execution/approval buttons are shown.
- Limits distinguish explicit `5h`, `weekly`, other and unspecified windows; no window defaults to five hours, complementary values are not invented, and invalid/unattributed values are unavailable. Actual bound Codex integration currently reports no model, action or quota, so the real view says so.
- Original Session 1/2 source and notification delivery remain intact. Scope remaining: Session 4 notification policy, Session 5 independent panels, Session 6 Timer, then user design feedback before Session 7.

Minimal live preview load: revision 19 loaded and screenshots captured on HDMI-A-1. Live count changed from 4 to **1**, excluding the 3 expired OpenCode snapshots. `review-assets/agents-session-{compact,list,detail}.png` show real source data; `agents-session-synthetic-{compact,detail}.png` show explicitly labelled synthetic metadata/limits and are not provider evidence. `capture_agents_preview.py` removes its synthetic record and leaves the island collapsed. Preview record: `review-assets/agents-session-preview.json`.

Before the user's visual-first steering arrived, targeted Python lifecycle/bridge tests passed **21**, agent/model JavaScript checks passed, and Qt agent tests passed **8** including setup/cleanup. Qt test fixture emitted placeholder-string warnings; it uses synthetic translations and is not production evidence. No detailed test expansion or acceptance runs after steering. Full regression, actual provider metadata/action support, announcements, focus under background updates and multi-display agent acceptance remain deferred; this is **not fully verified**.

Installation backup: `backups/20261109-193622/` (installed revision 18); initial source copies: `review-assets/session3-baseline/`. Current revision files are installed by `python install.py --restart-shell`. No media transport commands were sent. Full original spec is unchanged.

## Session 4 — Notifications

Started separately as **Dynamic Island - Notifications design preview**, thread `01a1c050-f6d2-7890-9b2a-3d7c83fa8977`, after Session 3 was installed and captured. Session 3 now coordinates only. Visual-first priority was propagated in the successor prompt.

Cover section 7 and notification privacy/history requirements. Fix duplicate forwarding (`Notifications.qml` currently calls both `osd.show` and `island.ingestNotification`), mismatched `message`/`summary`, expiry after collapse, grouping, priority/preemption and retained urgent items. Daemon delivery/security and DND remain authoritative. Suppress redundant events for the inspected agent. Persistent bell, history filtering/mark-read, bounded local retention/redaction, urgent acknowledgement/discoverability. Opening an original notification must never execute a sender action. Notifications preserve media/agent execution and selected/pinned categories. Test against actual daemon delivery plus isolated queue policy.

Status: **design preview ready and installed**, UI revision **20**, 9 November 2026.

- `NotificationView.qml` supplies the bell-driven history: All / Unread / Attention filters, wrapped title/body, app and time, mark-read, mark-all-read, explicit urgent acknowledgement, DND copy and an empty state. Urgent notices can remain above the selected activity without changing its category. The existing shared surface and compact cluster carry the notification presentation.
- Daemon forwarding now uses one `island.ingestNotification` call with the correct summary field; the older duplicate `osd.show` call is removed. Only admitted rows are forwarded. The original notification is opened for reading through the existing daemon, without invoking sender actions.
- The model includes app/group counts, priority ordering, pending/preempted keys, temporary informational duration and retained urgent/unread state. Hover/expanded state pauses the temporary duration; collapse resumes it. Exact-identity redundant-agent suppression accepts explicitly supplied provider/session metadata; existing generic daemon notifications supply no such identity, so no identity is guessed.
- History reuses the daemon's sanitized snapshots (including verification-code redaction), bounds the island view to 40 rows from the last 24 hours, and persists only read/acknowledgement IDs in `~/.local/state/omarchy/island-notification-read.json`. No notification body, execution payload or sender action is added to that file. Original daemon retention/security policy remains authoritative. Transient notifications do not persist their read state.
- **No test suites, new tests, runtime test scenarios or review/verification loops were run.** Installed, opened the existing history and captured the design only, as requested. The installer reported revision 20; this is a launch observation, not acceptance evidence. No synthetic notification or media transport command was sent.
- Preview: `review-assets/notifications-session-{compact,history}.png`; record: `review-assets/notifications-session-preview.json`. History capture contains existing local notification records, not generated test events. Final preview state is collapsed. Backup: `backups/20261109-194132/` (revision 19); source snapshot: `review-assets/session4-baseline/`.
- Detailed priority/preemption, grouping, DND, expiry, redaction, keyboard, persistence and lifecycle validation remain deferred. Per-app configurable rule controls and richer provider identity/action-required mappings remain detailed integration scope; the present preview uses existing daemon delivery policy. Do not claim Session 4 fully verified or the overall specification complete. Music/layout/Agents and all pre-existing edits are preserved.

## Session 5 — Independent pinned panels

**Paused at the user's request.** Session 5 acknowledged the stop and is idle. Partial uninstalled revision-21 source includes new `PinnedPanel.qml` and changes to `Osd.qml`, `install.py`, and `i18n/en.json`. Installed desktop remains revision 20. No tests, installation, preview captures or Session 6 creation occurred. Resume details are in [../handoff.md](../handoff.md); do not start automatically.

Started separately as **Dynamic Island - Pinned panels preview**, thread `01a1c055-9186-7831-8419-4285e8e70e97`, after Session 4 was installed and captured. Session 4 now coordinates only. Visual-first and explicit NO TESTING instructions were propagated; Session 5 must propagate them again to Session 6. Session 7 remains on hold for user design approval.

Cover section 3C and pin/drag/resize requirements. Music and Agents simultaneously visible, approximately 900–1080 px combined, independently pinned, movable/resizable/dockable within bounds. Preserve focus and position on background events. Responsive fallback, multiple monitor changes, no default editor obstruction, click-through outside actual surfaces. Current boolean `pinned` only holds one shared panel open.

Status: **design preview ready and installed**, UI revision **23**, 10 November 2026. Resumed in the same Session 5 thread after the user's explicit resume. The paused work originally targeted revision 21; intervening hide/show shortcut edits already advanced source to 23 and are preserved. The installer target now matches 23.

- `PinnedPanel.qml` provides independent Music and Agents windows reusing their existing views and live sources. Default widths are 450 + 500 px with a 16 px gap (966 px together), near the right edge below the compact cluster. Background telemetry does not set panel coordinates or request focus.
- Each panel has a move handle and resize corner, arrow-key move/resize alternatives, left/right docking, Float, a per-panel display chooser, Unpin to return to the hub, and × to close that pin. Escape releases keyboard focus while keeping the panel. `pinnedPanels` preferences store enabled state, geometry, dock and display in the existing local preference file.
- Geometry clamps to the selected display, stacks defaults on narrow widths, and uses a stable connected display fallback while retaining a disconnected display's name. Each fixed Wayland surface masks input to its card. These are implementation behaviors, **not validated acceptance claims**; monitor changes, edge cases, pointer/keyboard focus, resizing and click-through remain deferred.
- The compact hub remains available beside pinned panels. Closing another hub view no longer resets a pinned agent's detail. Existing global hide/show also hides the pinned surfaces without clearing their saved pins. Music, Agents, notification policy and the full original spec are preserved.
- **No test runs, new tests, runtime test scenarios, or verification/review loops.** Installed, opened Music + Agents, selected the existing live agent for display, and captured once. No synthetic data, media transport command, timer or notification event was sent. No QML load failure required a correction after install.
- Preview: `review-assets/pinned-session-panels.png`; record: `review-assets/pinned-session-preview.json`; launcher: `capture_pinned_preview.py`. Capture on the currently connected eDP-2 shows 450 × 420 px Music and 500 × 460 px Agents at y=114. There was no media source, so Music shows its unavailable state; model, action and provider quota remain unreported/unavailable. Both panels are left visible for design feedback.
- Reversible installation backup: `backups/20261110-064531/` (contains the pre-existing installed revision 21 with hide/show behavior). Original Session 5 source baseline remains in `review-assets/session5-baseline/`. Historical pause observations described revision 20 and must not override this newer record.
- **Detailed verification deferred.** Timer is still Session 6, and Session 7 still requires user design approval and a request for detailed work. This thread does not create Session 6; coordinating thread `01a1c27e-0470-7540-8f2c-7909656a2c03` owns that separate handoff. No overall completion claim.

## Session 6 — Timer integration and preferences

Status: **design preview ready and installed**, UI revision **24**, 10 November 2026. Separate thread `01a1c2b5-86e8-7040-9bdf-544245c5807b`; coordinator `01a1c27e-0470-7540-8f2c-7909656a2c03`. Sole implementation; Session 5 was idle. No successor created. Awaiting user design feedback.

- `TimerState.qml` owns one real timer: start, pause, resume and cancel. Remaining time derives from a wall-clock deadline with 250 ms display refresh, rather than accumulating tick decrements. Pausing saves the exact remaining milliseconds; resuming creates a fresh deadline. This is implementation detail, **not verified lifecycle evidence**.
- Presets (5/15/25/45 minutes), custom 1–1440 minutes and a bounded optional label are available from Settings → Set a timer, or `omarchy-shell island timerSetup`. `TimerView.qml` supplies setup and expanded countdown with end time, pause/resume and cancel. `TimerCompact.qml` shares the compact countdown and direct pause/resume action with the labelled sample renderer.
- Only running or paused Timer joins activity tabs, category order, preference/recency policy and the existing +N overflow. Inactive Timer remains a setup utility; no permanent inactive activity tab. Existing Music, Agents, independent pins, notifications and global hide/show edits are preserved.
- `~/.local/state/omarchy/island-timer.json` separately stores versioned timer state, deadline, paused milliseconds, selected minutes and label using atomic file replacement. Invalid saved activity falls back to inactive. Timer continues independently of hub visibility. The source implements overdue completion on shell restoration; there is no alarm service while the shell is stopped.
- Completion requests a saved completed receipt and sends one normal-urgency `notify-send` through the existing daemon, keeping its DND/history/priority policy. The island does not inject a second notification. No sound is requested. Crash timing, save failure, delivery failure and restore behavior remain unverified; dispatch is not guaranteed across a crash between persistence and daemon delivery.
- **No test runs, new tests, runtime test scenarios or verification/review loops.** Installed, opened setup, rendered a static sample and captured only. No real timer was started, paused, resumed, cancelled or completed during this session; no completion notification was sent. The paused `18:42` sample is visibly labelled illustrative and uses an isolated presentation object with no TimerState or persistence.
- Previews: `review-assets/timer-session-desktop.png` (installed setup alongside existing pins) and `review-assets/timer-session-sample.png` (labelled compact + expanded paused design). Record: `review-assets/timer-session-preview.json`; launcher: `capture_timer_preview.py`; static sample: `review-assets/timer-design/shell.qml`. Temporary sample process was terminated; installed setup remains open with both existing pins visible. No actual media source or provider action/quota data was invented.
- The first hot reload retained revision 23; the installer restored its backup `backups/20261110-065058/`. Restarting the shell loaded revision 24. The successful baseline installation backup `backups/20261110-065132/` contains revision 23. Final install, including the shared compact component, backed up intermediate revision 24 to `backups/20261110-065311/`. These are reversible installation snapshots, not test evidence.
- **Detailed verification deferred:** timer lifecycle, clock changes/suspend/restart, storage and notification delivery/DND, category/overflow, keyboard and screen-reader paths, multi-display layout, and existing combined behavior. No acceptance audit or full-spec completion claim. Stop here for user feedback; do not create Session 7 automatically.

## Session 7 — Full acceptance audit

Audit every explicit requirement against current files, tests and runtime evidence. Include source disconnection/staleness, text/privacy bounds, subscription cleanup, contrast/focus/announcements, reduced motion, multi-monitor/fullscreen/collision behavior and source provenance for lyrics. Optional audio capture may remain absent with an honest progress fallback; optional volume/output/tint may remain absent. Reconcile documentation and replace outdated verifiers with checks of the final design. Record gaps honestly; if a gap needs implementation, create a separately scoped session before claiming full completion.

## Handoff protocol

1. Read root AGENTS instructions, README, this file and the full spec; inspect the current worktree before editing. Other pre-existing modifications and backups must be preserved.
2. Implement exactly the next unfinished session, verify its real behavior and record evidence and remaining limits here.
3. Only after that implementation is complete, call the available Codex `create_thread` tool to start the following session, referencing this file and the spec (prompt limit is 1,000 UTF-8 bytes). Omit model to inherit the user's model. Record its returned thread identifier here. No concurrent implementations in this shared worktree.
4. Do not mark the original full-spec goal complete until Session 7 proves the entire objective. A completed increment is not completion of the full goal.

The original full-spec goal remains active. Once the next session starts, this original thread coordinates only: inspect the recorded live thread before any automatic continuation, and do not implement concurrently. Follow the successor chain until the final acceptance audit proves the original scope.
