# Wrapped expanded Music lyrics — 2026-11-19

The installed expanded Music view wraps long active lyrics at 16 px. The
lyrics area grows with the active line and retains its neighboring previews.
Run `python tools/check.py qml music` to verify
wrapping and scrolling at both regular and narrow player widths. The live check
showed the full line on HDMI-A-1 at the original paused position.

# Expanded Music lyrics — 2026-11-19

The installed expanded Music view renders the active synced lyric at 16 px
and neighboring lines at 12 px. Three lines fit in the existing lyrics area.
The Qt music suite and a live playback visual check passed.

# Music seek wave — 2026-11-19

The expanded Music seek wave is installed. Play a track and open Music to see
the wave move across the played portion. Pausing, scrubbing, and either
reduced-motion setting use a flat fill. The wave also applies in pinned Music.
Run `python tools/check.py qml music` for wave
lifecycle and seek regression checks. The restarted desktop island responded
while idle. Rendered Qt frames verified the waveform with a test track.

# Music seek dragging — 2026-11-19

Drag the Music seek bar to preview a position and release to seek. The thumb
and fill follow the pointer while held and stay at the requested position while
the player acknowledges the seek. The Qt MusicView drag checks cover clamping,
release outside the bar, delayed acknowledgement, and cancellation on a track
change. `review-assets/music-seek-drag-live.png` shows the installed drag.

# Music seek bar — 2026-11-19

The hover and playback progress animations are installed. Run the MusicView
hover and playback progress checks in `tests/music/tst_music.qml` with
`python tools/check.py qml music`. On the desktop,
hover a seekable track's progress bar to see the thicker track and thumb.
`review-assets/music-seek-hover-live.png` shows the resting and hovered states.

# Expanded island width — 2026-11-19

The shared expanded hub targets 440 logical pixels. Live checks covered all
seven hub views in both appearances on eDP-2. The original appearance was
restored and the hub was collapsed. Run `python tests/layout/compact_runtime.py`
to verify the expanded width, clock label fit, and centered compact resizing.

# Island notification previews — 2026-11-19

Closing the island releases the current urgent preview. Queued urgent previews
expire from the compact island while unattended and stay in Attention until
acknowledged. Run `python tests/live_notification.py` on a collapsed, idle island
with DND off to verify the daemon path. `tests/layout/compact_runtime.py` uses a
private D-Bus configuration without service directories to avoid launching desktop
portals. Follow the change-record requirements in `AGENTS.md` before handoff.

# Island clock date — 2026-11-19

The clock host now defaults to a date and time. The installed horizontal format
keeps 12-hour time and adds the date, for example `Thu 19 Nov 8:04 PM`. The compact
clock and expanded header share the host label. Right-click cycles the available
formats. Run `python tests/layout/compact_runtime.py` to check header fit and
compact resizing in both appearances.

# Globe and Weather bar visibility — 2026-11-19

The installed widgets hide on the island's current output. They remain on
other outputs and return when the island is hidden. Use the Globe and Weather
buttons in the expanded header to open their panels on the island display.
Run `python tests/live_bar_visibility.py` with one physical output to exercise
the installed shell with a temporary second output. The pre-install bar layout
is saved under `backups/20261119-174828/`.

# Compact content changes — 2026-11-19

The compact island uses a single centered width animation across activity
switches. Fitting lyrics stay centered during resizing. Both changes are
installed. `python tests/layout/compact_runtime.py` checks the activity handoff
on the desktop, and `tests/music/tst_compact_media.qml` covers lyric alignment.

# Compact pill resizing — 2026-11-19

Both sides of the compact pill grow and shrink around a fixed midpoint as
content width changes. The update is installed with a shell restart. Run
`python tests/layout/compact_runtime.py` from the desktop session to verify
intermediate widths in both appearances with synthetic clock labels.

# Dynamic Island easing — 2026-11-19

Slower transitions are installed with a shell restart. The hub takes 360 ms to
expand and 300 ms to collapse, and its geometry uses sine easing. Run the shared
surface checks with `python tools/check.py qml layout`.
Live checks covered both appearances on HDMI-A-1. The original appearance and
motion preference were restored. See `CHANGELOG.md` for installation and timing.

# Dynamic Island Settings — 2026-11-19

Settings revision 36 is installed. Appearance, Activities and Controls share
one panel, and Manual reveals the activity ordering controls. The Qt regression
checks are in `tests/settings/`. Run them with `python tools/check.py qml settings`. The live check used the eDP-2 display and restored
the original preferences and collapsed state. See `CHANGELOG.md` for the captures
and installation backup.

# Dynamic Island motion — 2026-11-18

The core motion pass is installed with a shell restart. The backup is
`backups/20261118-084712/`. Selected views switch immediately, pointer view
changes reveal only the incoming page, keyboard motion is scoped to the current
action, and a dragged pill settles from its release position. Lyrics and OSD
progress honor both reduced-motion settings.

Qt and model checks passed. Live checks covered pointer and keyboard category
navigation, drag release in the current one-pill layout, progress and expiry,
hover and click-through, and all three native header handoffs in both appearances.
Expanded lyrics were exercised in Qt. The live OSD check used the island motion
preference. See `plans/README.md` for coverage and `CHANGELOG.md` for details.

# Fan chart editor — 2026-11-18

Installed and restarted the shell. The fan chart now supports drag, keyboard
adjustment and one pair of exact-value fields for the selected point. Run
`python tests/live_hardware_transfer.py` to exercise the chart and preset
workflow. The reviewed island/notch captures and verification report are in
`review-assets/hardware-fan-curve-*`. Installation backup is
`backups/20261118-073339/`.

# Agent activity ring — 2026-11-16

Installed with shell restart; backup `backups/20261116-074142/`. The compact and
expanded session icons now share `AgentActivityRing.qml` with provider indicators.
All Working activity rotates the ring; the robot pulse and execution hourglass
are removed. Reduced motion keeps it still and hiding resets rotation. Existing
attention and completion symbols remain. `install.py` includes the shared ring.

All 19 Qt agent checks, idle-clock/media-handoff Node checks and installer check
passed. Source matches installed QML; two desktop frames visually confirm the
rotation. Evidence: `review-assets/agent-ring-live-{1,2}.png` and
`review-assets/agent-ring-verification.json`. Live visual verification covers
island appearance/current work; other lifecycle and motion gating use Qt tests.
Preserve unrelated uncommitted changes when continuing work.

# Monitor disconnect recovery — 2026-11-14

Installed with shell restart; backup `backups/20261114-225940/`. Display fallback
was correct but the compositor had closed the island surface. Main and pinned
windows now share `DisplayWindow.qml`, which restores requested visibility after
close/screen events settle. Hidden windows remain hidden and saved output choices
are preserved. The island is visible on eDP-2 with HDMI-A-1 still preferred.

Display model, installer regression, QML parsing, two real virtual-output hotplug
cycles, late-close and hide/re-enable checks passed. Run
`python tests/display_runtime/run.py`; evidence is under
`review-assets/display-recovery-*`. Temporary windows/output were cleaned up and
focus restored. Physical cable reconnection remains untested. Preserve unrelated
workspace changes when committing follow-up work.

# Fan curve clipboard and presets — 2026-11-14

Installed with shell restart; backup `backups/20261114-192953/`. Fan curves now
have Copy, Paste, Save and Load saved. Copy includes raw PWM and custom enable;
paste targets the selected fan/profile. Save replaces one local preset per
selection under `island-hardware/curves/`; loading/pasting changes only the draft
until Apply. See `HARDWARE.md` for format and persistence details.

All 15 hardware/installer checks, QML parsing and real desktop transfer checks
passed. Both appearance captures were visually reviewed. Clipboard/preset,
pointer/focus/style restored, panel collapsed and ASUS settings unchanged.
Evidence: `review-assets/hardware-transfer-verification.json` and
`hardware-transfer-{island,notch}.png`; rerun `python tests/live_hardware_transfer.py`.
Preserve unrelated workspace edits when committing future work.

# Idle agent clock fallback — 2026-11-14

Installed with shell restart; backup `backups/20261114-125705/`. Open Ready,
Inactive and Interrupted sessions return to the compact clock. Working sessions
and Waiting/Error attention still surface Agents; following or preferring an
idle session does not hold the compact pill open. Idle sessions and quota remain
available in the expanded Agents panel. Compact rows/provider indicators exclude
idle sessions.

Five Node model suites and 36 agent/Codex Python checks passed. The installed
plugin matched the source; live compact state excluded the idle session while
this conversation was working. `tests/live_agent_idle.py` verified the installed
QML's work/idle/resume/attention transitions in both appearances using isolated
preferences and synthetic lifecycle data. Captures were visually inspected;
see `review-assets/idle-clock-verification.json` and `idle-clock-SYNTHETIC-*.png`.
Actual production turn completion could not be observed during this active turn.

# Hardware icon tab — 2026-11-14

Hardware now uses a compact chip icon with its translated accessible name and
hover/focus tooltip. Installed with shell restart; backup
`backups/20261114-080741/`. QML parsing, visual inspection and real pointer
activation passed in both appearances; panel collapsed and pointer/focus/style
restored. See `review-assets/hardware-icon-verification.json` and the two
`hardware-icon-*.png` captures. Hardware settings were untouched.

# Live keyboard lighting — 2026-11-14

Installed with shell restart; backup `backups/20261114-080132/`. Keyboard RGB
sliders and number fields now apply automatically, as do effect, brightness and
speed. Writes are throttled/serialized without disabling the slider, and queued
edits survive older acknowledgements. Apply appears only for a keyboard error
retry. Fan curves retain manual Apply and their drafts survive RGB updates.

QML parsing, 10 hardware/installer unit checks and the real desktop hardware
verifier passed. The verifier checks multiple ASUS updates during continuous
movement, updates before release, the final drag value, number fields and
brightness, plus fan isolation/draft preservation and both appearances. Original
hardware settings, pointer and focus restored; island collapsed. See
`review-assets/hardware-verification.json` and `HARDWARE.md`. Each applied write
still saves a before snapshot; actual update latency depends on asusd. Preserve
unrelated workspace edits when committing future changes.

# Hardware controls — 2026-11-13

Revision 35 is installed with shell restart, backup `backups/20261113-233002/`.
Hover the island and select Hardware. RGB and fan curves are separate graphical
sections; fan changes require the user's manual Apply. Applying one feature
preserves drafts in the other. Three-second sensor refreshes leave fields active.
See `HARDWARE.md` for operation and bridge details. The standalone ROG Control
Center package is optional; the island talks directly to asusd 6.5.0.

All 10 hardware/installer unit checks, island models, and the real pointer/keyboard
hardware verifier passed. The verifier restores exact lighting and fan settings,
checks all three fan selectors and both appearances on eDP-2, and collapses the
island. Evidence: `review-assets/hardware-verification.json` and
`hardware-keyboard-live.png`, `hardware-fans-live.png`, `hardware-notch-live.png`.
Thermal ramp response was not measured under load; other ASUS USB IDs are not
supported by this laptop-specific bridge. Preserve unrelated uncommitted work.

# Hover and click-through recovery — 2026-11-13

Compact pill input regions now use explicit window coordinates, including the
cluster's animated position; inactive regions are empty and pill gaps pass input
through. The panel region uses its window-relative bounds. Panel handoff hover
suppression has a 400 ms timeout. Installed and shell restarted, backup
`backups/20261113-225703/`. Real hover + header-click tests passed all 18 cases
across HDMI-A-1, eDP-2 and DP-3 in both appearances. A disposable window beneath
the island received six transparent-area clicks on HDMI-A-1, with hover expansion,
exit collapse and keyboard focus also checked. See `tests/live_input.py`, the
updated `tests/live_bar_controls.py`, and their evidence JSON. The earlier IPC
opening checks did not establish that hover worked; keep the real hover path.
All 11 shared-surface QML checks and island models passed. Probe removed,
preferences/pointer/focus restored, island collapsed, no media commands sent.

# Bar panel output routing — 2026-11-13

Fixed world-clock/weather/calendar opening on the laptop after a click on
HDMI-A-1. Use `shell.toggle` with the plugin ID, so Omarchy chooses the live
widget on the clicked/focused display; the calendar plugin ID is
`d-flint.island-clock`. Avoid calling per-widget global IPC for panel opening:
it selects the first registered monitor instance. Installed with shell restart,
backup `backups/20261113-225120/`. All 18 real header-click cases passed on
HDMI-A-1, eDP-2 and DP-3 in both appearances, with compositor output assertions.
See `tests/live_bar_controls.py` and its recorded verification JSON. Original
display preference, appearance, pointer and focus restored; playback preserved,
island collapsed. Keyboard activation follows Omarchy's focused-output policy.

# Covered bar controls — 2026-11-13

Hover the island to access the clickable clock, world-clock and weather controls
in its header. Each opens its existing native panel and closes the island so it
cannot cover the popup. The clock retains right-click format cycling and
middle-click timezone selection. Installed with shell restart; final backup
`backups/20261113-224115/`. All six panel-opening clicks passed across island
and notch styles, including input/focus release. See the latest changelog and
`review-assets/bar-controls-verification.json`. Appearance and pointer restored,
playback preserved, island collapsed. Secondary clock clicks and keyboard
activation were not separately exercised.

# Remaining quota display — 2026-11-13

Installed consistent remaining-capacity labels and meters across Agents overview,
detail and compact status. Provider telemetry stays unchanged; used-only readings
are converted for display. Backup: `backups/20261113-222816/`, with shell restart.
Quota conversion/model suites and all 19 Agents QML tests passed, including meter
fill. Live screenshot `review-assets/quota-remaining-live.png` confirms both
providers show remaining percentages. Playback preserved; panel left collapsed.

# Music/agent handoff — 2026-11-13

Installed the compact playback priority fix with shell restart; backup
`backups/20261113-220522/`. Music keeps its existing inline working-agent logo
and indicator across ordinary agent phase changes; completion retains music.
Attention states and explicit Agents preference still take priority. Live music
plus Codex working was visually confirmed in
`review-assets/media-agent-handoff-live.png`. Completion and priority exceptions
passed `node tests/unit/node/test_media_agent_handoff.mjs`; the island, indicator and capacity
model suites and 41 agent/Codex/lyrics Python tests passed. Live task completion
was not captured while this conversation remained working. Preserve playback.

# Current handoff — 2026-11-12

The Codex follower discovers logs currently held open by local Codex processes
and checks the bound session is open before reporting it online. See the latest
changelog entry for installation and verification.

The island now uses a uniform translucent dark glass tint without the white
gradient or inner highlight. Installed and shell restarted; live visual and
compositor blur verification remain outstanding.

The Codex binding now follows the current conversation. After install and shell
restart, live state showed music playing, Codex working and its provider in the
music pill. The binding is session-specific and will need updating in a new
conversation; the provider's rendered appearance was not independently captured.

The lyric duration and OSD settings-expiry fixes are installed and verified.
The shell was restarted; nine lyric tests and `tests/live_osd.py` passed. The
private-bus MPRIS MusicView handler regression also passed. Continue the full
feature audit using `TEST_AUDIT.md`; physical shortcut activation remains open.

DND state changes now synchronize from the daemon to the island, and the
island respects daemon-approved exceptions. Live tests passed suppression,
critical exception and preview resumption after DND; see the newest changelog.

Clock model tests cover formatting, ISO week boundaries, leap years and 2,604
calendar grids in UTC, Santiago, Havana and Apia time zones. The real calendar
shell layer opened and closed through clock IPC; a physical clock click and the
popup's detailed interactions remain unverified in this audit.

The shortcut configurator now recognizes its existing Hyprland Lua binding;
the fix is installed and reselecting it succeeds without changing bindings.
A synthetic keypress did not trigger the compositor shortcut, so physical
activation is unverified. Both virtual modifier and virtual key-down/key-up
sequences failed to trigger it, while the island's IPC hide/show action passed.
Direct dispatch of Hyprland's internal Lua action was unavailable. Synthetic
PCM tests passed for audio silence, a 500 Hz band, partial frames, missing sink
and monitor cleanup. DND suppression and fixed/follow-focused placement
across connected displays passed, and original settings were restored.

Malformed OSD maximum values now fall back to 100; the installer includes the
OSD model. The fix is installed, with model, installer and live OSD checks
passing; see the latest changelog entry. Continue the full feature audit.

The notification acknowledgement delegate lifecycle was fixed and installed;
see the newest changelog entry. Real transient normal delivery and expiry passed;
a real transient critical notice was acknowledged via a virtual pointer and
confirmed read, acknowledged and no longer active. The exact test notice was
dismissed and the pointer restored. The Agents pin/unpin, reversible appearance
and layout settings, and audio-monitor response to reduced motion also passed.
An isolated real Quickshell timer passed paused-state persistence across restart,
completion persistence, delivery through the real notification daemon, and no
repeat dispatch after restart. The live timer's start, pause, resume and cancel
controls passed; its originally absent state file was restored. A live Agents
panel passed pointer dragging, resizing, left/right docking, float mode,
keyboard movement and selecting another connected display; saved panel
settings and pointer were restored. Pinned-panel keyboard resizing passed live.
Compact timer pause/resume passed both with a test timer and a live countdown;
the temporary timer was cancelled and its originally absent file restored.
Continue the feature audit, preserving user playback and state.

Read [CHANGELOG.md](CHANGELOG.md) first for the latest installed Agents, sizing,
and compact-media changes, their implementation, and outstanding verification.
The older handoff below is historical: its statements about repository status,
missing project documents, installation revision, and required next steps are
not current. The workspace is Git-tracked and contains uncommitted changes;
preserve them. `PRODUCT.md`, `DESIGN.md`, and workspace guidance now exist.

The latest audio visualizer installation needs a live desktop check. It reads
the default output monitor, not necessarily an individually routed player's
output; confirm bars respond and monitoring stops when playback or motion is
disabled. Check compact and expanded layouts for clipping without changing the
user's media playback or leaving a preview open. Preserve the existing design
and user configuration. Add a dated entry to `CHANGELOG.md` for future changes,
including tests, installation and known limitations.

# Historical handoff — Dynamic Island / notch polish

The user explicitly requested a fresh Codex session because the context was long.
Continue the authorized work; do not restart the design review or ask for permission
again. They want **notification readability and eye candy**, with **the clock inside
the capsule**. Preserve the dark frosted glass and live Codex-session connection.

## Workspace and environment

- Project: `/home/d-flint/Work/dynamic-island` (not a Git repo).
- Installed user plugins: `~/.config/omarchy/plugins/d-flint.osd/Osd.qml` and
  `~/.config/omarchy/plugins/d-flint.notifications/Service.qml`.
- `Notifications.qml` in the workspace is the service source snapshot.
- Omarchy / Hyprland Lua / native Qt Quick + Quickshell, **not a web app**.
- Read the Impeccable and Omarchy skills (plus Omarchy plugins/capture guidance).
  No PRODUCT.md, DESIGN.md or AGENTS.md was found here or in workspace parents.
- Desktop IPC needs `require_escalated`; in the sandbox `omarchy-shell` misleadingly
  says it isn't running. Source reads/writes in the workspace are permitted.
- Never edit `/usr/share/omarchy`; user-owned plugins/config only.
- User dislikes long delays and repeated permission questions. Provide concise
  progress updates and complete the actual installed result.

## Completed before the latest refinement

- Two independent reviews found notification truncation, invisible pin state,
  keyboard gaps, and notch clock occlusion. Full baseline report already delivered.
- Both styles gained real dark glass using a scoped `dynamic-island` Hyprland
  blur rule (`glass.lua`, installed in a marked block in `~/.config/hypr/looknfeel.lua`).
- `CodexStatus.py` follows one exact existing session's JSONL lifecycle locally;
  no network/model calls, hooks, or new Codex runtime. The current CLI session
  runs outside the shared daemon, so daemon thread/read incorrectly says notLoaded.
- `codex-session.json` pins ID, rollout path and title. It currently follows the
  **old** conversation `01a1be86-abe4-7392-bbe1-6e224f502c0b`. For this continuation,
  update it to the new session's CODEX_THREAD_ID and resolve rollout_path from
  read-only `~/.codex/state_5.sqlite` (threads table). Prefer name over title.
- Seven lifecycle tests passed (`python tools/check.py python test_codex_status`).
- Existing screenshot evidence is in `review-assets/`; `codex-glass-*` captures
  show the previous installed glass version, not the latest refinement below.

## Latest source changes (already applied AND installed)

- `Osd.qml` now has uiRevision 3: persistent capsule clock, wrapped notification
  title (3 lines) + body (6 lines), app header, Open notification/Dismiss actions.
- Event expiry scales with length and pauses while hovered or pinned.
- Glass has subtle tonal shading and a lit rim; a three-bar activity mark animates
  during actual work/playback, respecting reduced motion and visibility.
- Compact widths grew to fit the clock. Main expanded heights are now 232 with
  media / 184 without. Fixed compositor surface is now 396x412 on this display.
- Explicit Pin/Unpin button added to expanded footer. Geometry motion 280/220 ms.
- Notification service forwards actual bodyLine, app and key, skips previews for
  restored history rows, and exposes `notifications openFromIsland <key>` to select
  a live/history notification for reading without invoking sender actions.
- `install.py` backs up both plugins and appearance config, validates Hyprland,
  installs, restores style and collapses the capsule. Its reload validation checks
  `uiRevision == 3`. Always use `python install.py --restart-shell`: two prior
  rescan/hot-reload attempts retained old instances; shell restart worked.
- Latest install completed successfully, backup:
  `backups/20261109-120433`. No running install process remains.
- Qt parser checks succeeded for both QML files, lifecycle tests still passed.
- **Latest refinements still need live visual/functional verification.** The
  install's immediate startup snapshot had clock `""` and codex offline/empty;
  this may be initialization timing, but verify and fix rather than assume.

## Important user correction

I previously left the widget pinned open as a preview. The user asked why it
stayed open without hovering. I acknowledged the mistake and cleared it.
**Always collapse previews in a finally block. Never leave it pinned open.**
The last installer explicitly left `expanded=false, pinned=false, style=notch`.

## Finish next

1. Read live `omarchy-shell island state` after startup; ensure clock nonempty,
   correct Codex session and phase, and no QML warnings from new code. Fix if needed.
2. Inspect rendered compact/expanded notch and island, plus long notification
   previews. Use cropped `grim` screenshots and `view_image`; no unrelated content.
3. Verify title/body wrap, clock placement, footer actions and no clipping. Test
   reading pause (pin is controllable via IPC), expiry and monotonic/fixed-surface
   motion. `verify.py` motion expectations were updated to 232/184; do not run it
   wholesale casually because it changes DND and sends real notifications.
4. A transient local `notify-send --transient` can exercise actual forwarding;
   dismiss the exact test notification afterward. Preserve DND and history.
   Do not play/pause/skip/change the user's real media (user is now playing music).
5. After any fixes, install using the backup script with shell restart, recheck,
   and finish with a brief outcome + screenshot link. No further critique menu.

## Tools / known details

- Qt tools are `/usr/lib/qt6/bin/qmlformat` and `qmllint` (not on PATH).
  qmlformat parses successfully; generic qmllint cannot resolve qs.Commons.
- Impeccable launcher failed Permission denied for context/detector/storage.
  It produced no detector count; do not describe it as a clean automated scan.
- `hyprctl layers -j` gives layer geometry. Monitor eDP-2 was logical 1440x900,
  global y780, scale2, but query again rather than hardcode screenshot coordinates.
- Old `hyprctl dispatch movecursor` failed; Hyprland now uses Lua dispatch APIs.
- `uiRevision`, `clock`, `pinned`, `hovered`, `notification`, title/body line counts,
  and eventTimerRunning are exposed in island state for targeted verification.

## Continuation completed 2026-11-09 12:08

- Fixed empty clock: Qt.formatTime's third argument is not a locale overload;
  use Date.toLocaleTimeString(locale, format). Corrected date formatting likewise.
- Rebound session to 01a1beb3-4c2c-7410-8fcb-59043214ebc8, name
  "Finish Dynamic Island polish", resolved from read-only threads database.
- Installed with restart and backup `backups/20261109-120708`.
- Seven lifecycle tests and QML parser passed. Live compact/expanded styles,
  actual transient notification forwarding, 3-line titles/6-line bodies,
  pin pause, hover pause/resume, expiry, fixed surface and monotonic motion passed.
- Inspected screenshots; clock and actions remain visible with no clipping.
  Current shell log has no new QML runtime errors from the island.
- DND and media untouched; exact transient check dismissed. Final state restored
  notch, expanded=false, pinned=false, hovered=false, clock nonempty.
- Final screenshot: `review-assets/final-readable-notification.png`.
  `live_check.py` provides scoped checks without toggling DND or changing media.

## Bar clock replacement completed 12:22

Island now sits at y=0 in both styles, replacing the separate center clock.
User-owned `clock-host/` retains original calendar/date format/timezone behavior,
installed as d-flint.island-clock in bar center with a reserved 380px slot.
Clock label synchronized from the host, including locale and configured format.
Click island clock: calendar; right-click: cycle format; middle: timezone picker.
Calendar opening and format cycling verified live, original format restored,
calendar and island closed. Backup includes shell.json and clock host in addition
to previous files, latest `backups/20261109-122234`.
Screenshot: review-assets/final-bar-island.png. Media playback untouched.

## Synced lyrics completed 12:31

Added Lyrics.py: bounded LRCLIB HTTPS lookup, strict title/artist/duration match,
normalized browser titles, LRC timestamps and instrumental gaps, local cache.
Osd.qml fetches on track changes with stale-response protection. Current line
follows MPRIS position every 200ms while playing, and on position/seek events.
Compact line scrolls within its own clipped area; Codex and clock stay fixed.
Expanded player height is now 292px with lyric block. Fallback retains title.
Eleven unit tests pass and live matched current track (38 timed lines), rendering,
notification wrapping, pause/expiry and fixed-surface motion checks passed.
No media commands or DND changes. Previews collapsed in finally blocks.

## Harness compatibility and focused display completed 2026-11-09 15:39

- Added AgentStatus.py, Reporter.mjs and harnesses/ adapters. The island keeps
  its legacy codex IPC field and adds session, including the actual provider.
  Exact provider/session selection persists; auto mode prefers active work.
- Installed OpenCode 2 Plugin.define entry point, Command Code ModApi observer,
  and Antigravity's named global lifecycle hook group. Existing pet plugins and
  unrelated hooks remain intact. install_harnesses.py maintains backups and a
  manifest; latest install is backups/harnesses-20261109-153849-487016.
- Automatic approval review rejected the initial Antigravity PreToolUse hook.
  It was removed entirely before installation. Antigravity reports model start,
  post-tool activity and stop states, with no permission/question-wait inference.
- Antigravity's documented camelCase payloads and hook file shapes are covered
  by integration tests; no active Antigravity app was available for a live run.
  OpenCode 1 has a separately selectable legacy entry point. Installed versions
  checked: OpenCode 2.2.6 and Command Code 1.88.5.
- Python regressions: 21 pass. JS adapter integrations: 4 pass using
  `node tests/unit/node/test_harnesses.mjs` (this Node build's --test reports only file-level
  results). QML parser passes. Native OpenCode plugin is active; check_opencode.py
  verified native form -> waiting -> cancellation -> working -> cleanup through
  the live island, without a model request. Test session and snapshot removed.
- User reported the island missing: the unassigned layer surface had stayed on
  DP-3 after reload. User requested following the focused display. Osd.qml now
  binds screen to Hyprland.focusedMonitor; verified binding AND actual compositor
  placement on eDP-2, HDMI-A-1 and DP-3, restoring original focus afterward.
  Backup: backups/focused-monitor-20261109-153248. IPC includes screenName.
- Another agent was editing UI concurrently; user confirmed preserving its work.
  Integration patches preserved that agent's current layout and uiRevision 9.
  Final installed QML, translations, follower and adapter files match source.
  Final state: collapsed, unpinned, clock present. Media and DND untouched.
- README.md documents install, per-provider capabilities, exact pinning, generic
  bridge commands, expiry behavior, privacy and validation limits.

## Visible compact harness status completed 2026-11-09 15:45

- User's screenshot showed only media and clock. The compact row hid Ready while
  music played; the fallback binding also still followed the older UI session.
- Rebound codex-session.json to current conversation
  01a1bf34-aafe-7601-90ad-1abf88090f90, verified against the read-only threads DB.
  The title is "Dynamic Island harness compatibility".
- Compact status now always shows the selected harness and phase, including
  Ready with media. Uses translatable agentCompact pattern and plain-text labels.
  Layout, media, focused-display behavior and the other agent's UI are preserved.
- uiRevision is now 10; installer follows it. Installed with backup
  backups/visible-harness-20261109-154512, then restarted the shell.
- All 25 existing tests and QML parser pass. Live IPC reports
  compactSessionVisible=true and compactSessionText="Codex · Working" for the
  current conversation. Inspected review-assets/visible-harness-compact.png:
  full label, centered clock and media are visible. Final state unpinned and
  collapsed; no media commands or DND changes.
