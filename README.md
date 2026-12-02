# Dynamic Island for Omarchy

Use the [file tree and element map](FILE_TREE.md) to find the source for a panel,
control, or helper. The [project memory](memory/README.md) links the current
handoff, implementation history, and decisions.

## Installation (Omarchy)

This project targets **Omarchy + Hyprland only** (`omarchy-shell`, `omarchy-plugin-catalog`, `hyprctl`, `~/.config/omarchy/shell.json`, `~/.config/hypr/hyprland.lua`, and `~/.config/hypr/looknfeel.lua`). Non-Omarchy desktops are not supported.

### Prerequisites

- **Omarchy** desktop running **Hyprland** and **`omarchy-shell`** (with `omarchy-plugin-catalog` and `hyprctl` available in `$PATH`).
- **Python 3** (standard library only; no `pip` packages are needed to install).

### Optional / feature-specific dependencies

- **Audio tab**: [EasyEffects](https://github.com/wwmm/easyeffects) (8.3+) with saved output presets.
- **Hardware tab**: ASUS ROG Zephyrus G14 (`GA403UV`) / `asusctl` hardware support for keyboard RGB, Slash light, and fan curves (plus optional `udev` hwdb key remapping and Hyprland bindings documented in [HARDWARE.md](HARDWARE.md)).
- **Agents tab hooks**: Run `python install_harnesses.py` (separately from `install.py`) to install local lifecycle hooks for OpenCode, Command Code, and Antigravity. Codex live process discovery and Hermes runtime status work automatically without hooks.

### Clone and install

```bash
git clone <repository-url>
cd dynamic-island
python install.py
```

If the shell does not hot-reload cleanly or this is your first install, restart `omarchy-shell` as part of installation:

```bash
python install.py --restart-shell
```

Optional flags:

- `--clock-format "<format>"`: override the `d-flint.island-clock` bar format string in `~/.config/omarchy/shell.json`.
- `python install_harnesses.py`: install optional Agent CLI/IDE hooks (`--opencode-version 1` for legacy OpenCode plugins).

What `install.py` does:

1. Bootstraps `~/.config/omarchy/plugins/d-flint.osd` and `~/.config/omarchy/plugins/d-flint.notifications` from Omarchy's built-in `omarchy.osd` and `omarchy.notifications` via `omarchy-plugin-catalog` if they do not exist yet, and activates them in `~/.config/omarchy/shell.json`.
2. Installs the Dynamic Island QML/Python bundle, notification service override (`Service.qml`), `d-flint.island-clock`, and bar-widget wrappers (`d-flint.island-elsewhen` / `d-flint.island-weather` when present in your bar layout).
3. Adds scoped glass blur rules to `~/.config/hypr/looknfeel.lua` and display capture/apply hooks to `~/.config/hypr/hyprland.lua`, then validates with `hyprctl reload` and `hyprctl configerrors`.
4. Snapshots modified user configuration under `backups/<timestamp>/` before applying changes and automatically rolls back all modified/newly created files if Hyprland or `omarchy-shell` fails to load.

### Uninstall / restore from backup

To temporarily return to stock Omarchy overlays while keeping the cloned plugins installed, see [Remove / return to standard desktop overlays](#remove--return-to-standard-desktop-overlays) below (`omarchy plugin disable d-flint.osd`, `omarchy plugin disable d-flint.notifications`, `omarchy plugin enable omarchy.osd`, `omarchy plugin enable omarchy.notifications`, `omarchy restart shell`).

To completely remove Dynamic Island and restore your pre-install desktop config from a `backups/<timestamp>/` snapshot:

```bash
# Replace <timestamp> with the backup folder printed by install.py
cp backups/<timestamp>/looknfeel.lua ~/.config/hypr/looknfeel.lua
cp backups/<timestamp>/hyprland.lua ~/.config/hypr/hyprland.lua
cp backups/<timestamp>/shell.json ~/.config/omarchy/shell.json   # if shell.json existed beforehand
rm -rf ~/.config/omarchy/plugins/d-flint.osd \
       ~/.config/omarchy/plugins/d-flint.notifications \
       ~/.config/omarchy/plugins/d-flint.island-clock \
       ~/.config/omarchy/plugins/d-flint.island-elsewhen \
       ~/.config/omarchy/plugins/d-flint.island-weather
hyprctl reload
omarchy restart shell
```

## EasyEffects output presets

Hover the island and open **Audio** with the speaker button. The strip shows
the centered preset and one neighbor on either side. Wheel or drag to loop
through the presets as they fade in and out at the edges. When scrolling settles,
the center preset applies automatically. Click a preset to center and apply it,
or use Tab to focus it and Enter or Space to apply it. Audio is available without
music, and the picker stays open after switching. The outline marks the last
preset EasyEffects reports loading. EasyEffects starts hidden when needed.

## Display arrangement

Open **Displays** beside Audio and Hardware. Select a connected display by
model and connector. Displays marked **Off** stay in the list so you can turn
them back on. Hyprland moves windows and workspaces off a disabled display.

Drag a tile to arrange it. Nearby edges snap together. Focus a tile and use
the arrow keys to move it by 10 logical pixels, or hold Shift for one logical
pixel. Choose **0°**, **90°**, **180°**, or **270°** for the selected display.
The map uses each display's scale and orientation, allows gaps and negative
coordinates, and flags overlapping tiles before Apply.

Select the current **Refresh rate** to see the rates Hyprland advertises for
that display at its current resolution. Choose a rate and use **Apply** to
preview it with any other staged layout edits.

**Apply** previews the layout for 15 seconds after Hyprland verifies it.
Select **Keep changes** to save, or **Revert** to restore the previous layout.
The timer runs independently of the shell. If you turn off the island's
display, confirmation opens on a remaining display. **Settings → Display**
keeps your choice for where the island appears when that display returns.

Confirmed overrides live at `$XDG_STATE_HOME/omarchy/island-displays.json`
(default `~/.local/state/omarchy/island-displays.json`). When no saved enabled
display is available, the controller temporarily enables the laptop panel or
another connected display. A usable external display takes precedence over a
closed laptop panel.

The installer backs up `~/.config/hypr/hyprland.lua` and places two marked
capture and apply blocks around it. The hook reuses the evaluated monitor rules
and leaves `monitors.lua` intact. To remove the integration, remove both marked
`dynamic-island display` blocks and run `hyprctl reload`. To stop the
controller in the current session, remove the generated
`$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/island-display-base` file.
Keep the state file if you intend to reinstall and restore your saved layout.

## Hardware controls — revision 35

Hover the island and choose **Hardware** for independent graphical keyboard RGB
controls and manually editable CPU, GPU and middle-fan temperature curves.
Keyboard lighting updates live as you edit; fan curves use explicit Apply.
Use BIOS curve restores firmware control for the
selected fan/profile. See [HARDWARE.md](HARDWARE.md) for use, persistence and checks.

Recent implementation and verification history is recorded in
[CHANGELOG.md](memory/CHANGELOG.md); [HANDOFF.md](memory/HANDOFF.md) identifies current
follow-up work. The older revision notes below are historical where superseded.

Antigravity CLI sessions report their live state and quota buckets through the
CLI's documented status-line feed. `python install_harnesses.py` configures this
feed and preserves an existing custom status-line command. Restart an already
running CLI session to load the configuration. Each bucket retains its own name,
remaining value and reset time; the report time is when the CLI supplied the
snapshot, not necessarily when the server refreshed it. Closed sessions go
offline when their CLI process exits. The app and IDE continue to use hooks.

Revision **34** implements the Agents live-work and shared-capacity redesign.
The compact pill shows state, session summary, provider-labelled capacity and an
independent attention count. Hover opens an overview with provider capacity above
a bounded session list. Select a row to inspect it; **Follow this session** changes
the compact follower, **Follow automatically** restores automatic selection, and
**Pin panel** keeps the Agents panel open independently.

Capacity appears once per provider, assuming one account per provider on this
desktop. Reports use optional ISO-8601 `observedAt` timestamps from the actual quota
observation; heartbeats do not refresh them. Each window selects one whole report.
Expired readings say **Awaiting updated usage**, and legacy readings say **Report
time unavailable**. No quotas are added, averaged, or reset to zero.

Verification and the three implementation increments are documented in
[AGENTS_REDESIGN.md](AGENTS_REDESIGN.md). Both appearances were reviewed with live
telemetry and temporary, clearly labelled synthetic cases. See the
[desktop evidence](review-assets/agents-redesign-verification.json) and
[pointer navigation recording](review-assets/agents-redesign-navigation.mp4).
The following older revision notes describe historical previews.

Revision **26** fixes hover handoff: compact and expanded surfaces share their
hover state, collapse rechecks pointer occupancy, and expansion keeps the original
pill footprint under the pointer. Size settings from revision 25 are preserved.
No tests or runtime scenarios were run; detailed verification remains deferred.

Revision **25** follows the user's design feedback: compact pills are 44px tall
with narrower activity widths (220px Music / 240px Agents). Hover an activity for
180ms to expand; leaving the surface collapses the hover preview after 280ms.
Hover does not take keyboard focus. Click still opens a persistent focused view;
Pin remains an explicit action. Expanded panels are smaller, with scrollable
content. The demonstration pins are closed after installation.
No tests or runtime scenarios were run; detailed verification stays deferred.

Session 6 Timer is installed as a **design preview** at revision **24**.
Open Settings → Controls → Set a timer, or `omarchy-shell island timerSetup`. Choose a
preset or 1–1440 minutes and an optional label. Running and paused timers join
the activity tabs, compact cluster and overflow; inactive Timer has no permanent
tab. The compact pill has a direct pause/resume control. The expanded view adds
cancel, remaining time and the real scheduled end time. Timer preferences,
deadline and paused remainder are saved in
`~/.local/state/omarchy/island-timer.json`. Countdown uses the saved wall-clock
deadline, including time spent asleep or hidden. Completion uses the existing
notification daemon; if the shell was stopped, it dispatches when restored.
Preview: `review-assets/timer-session-desktop.png`; the separate
`timer-session-sample.png` is explicitly illustrative. No timer was started and
no completion event was sent for the preview. No tests or runtime scenarios were
run. **Detailed verification is deferred; awaiting user design feedback.**

Session 5 independent pinned panels is installed as a **design preview** at
revision **23**, preserving the later hide/show shortcut changes. Music and
Agents can stay open together; each panel has a draggable header, resize corner,
keyboard move/resize controls, left/right docking, and a saved display choice.
Pin an expanded activity, or use `omarchy-shell island pinCategory music` and
`omarchy-shell island pinCategory agents`. Unpin returns it to the hub; × closes
that pinned panel. Escape releases its keyboard focus without closing it.
Preview: `review-assets/pinned-session-panels.png`. No tests, runtime scenarios,
or verification/review loops were run. Detailed verification is deferred.

Session 4 Notifications was installed as a **design preview** at revision 20.
The persistent bell opens All / Unread / Attention history with mark-read and
urgent acknowledgement controls. Notification forwarding uses one daemon-approved
path, and history reuses daemon-redacted snapshots. The island shows at most 40
items from 24 hours; only read/acknowledgement IDs are additionally persisted.
Preview: `review-assets/notifications-session-history.png`. No tests or validation
scenarios were run; detailed verification waits for user design approval.

Session 3 Agents is installed as a **design preview**. Detailed acceptance is
deferred until the user reviews the complete design. `AgentView.qml` provides the
live list and exact selected-session detail, observed-state timeline, and
source-labelled 5-hour / weekly / unspecified limits. Disconnected snapshots do
not inflate the live count. No remote execution or approval actions are exposed.
The bridge accepts optional `--metadata-json` with `name`, `model`, `project`,
`action`, `tool`, `context`, `activity` (`thinking` or `executing`) and `limits`.
These are explicitly opted-in display labels: redact paths/secrets before sending.
Limits need a `source`; an omitted `window` remains unspecified, never 5 hours.
The bound Codex session also supplies rate limits when its local log reports them;
other built-in adapters supply lifecycle only and do not infer model or quota.
Codex usage is last reported usage, cleared after its reported reset time until
a newer reading arrives. The compact pill includes the five-hour value when known;
the selected agent's detail shows the other reported windows.
Screenshots: `review-assets/agents-session-*.png`; synthetic previews are labelled.

# Dynamic Island for this desktop

The desktop-first redesign is being implemented **one implementation per Codex
session**. See [IMPLEMENTATION_SESSIONS.md](IMPLEMENTATION_SESSIONS.md) for the
completed music increment, verification commands, remaining scope and next-session
handoff. The shared unpinned hub is now installed at UI revision **24**.
Hover an activity to expand it; click to keep it open. Click outside or press
Escape to collapse. The bell always opens history, and the gear opens settings.
Settings groups shape, placement, compact width and display under **Appearance**.
Under **Activities**, choose a preferred activity and select **Manual** to reveal
Up and Down reorder buttons. Dragging a pill or pressing Alt+Left/Right on a
focused pill also sets manual order. **Controls** holds the visibility shortcut,
reduced motion and timer access. At narrow widths, `+N` opens a chooser for hidden
activities.

The cluster sits below the reserved top-bar strip, and the normal calendar clock
label is restored in the bar. Clock text also remains in the expanded hub. Both
rounded and square-top appearances remain available. Category changes retain a
single surface that resizes smoothly, with immediate keyboard and reduced-motion paths.

Session 2 verification: `node tests/unit/node/test_island_model.mjs`, `python tools/check.py python test_shortcut`, Qt Quick tests in `tests/layout`, and `python tools/verify_layout.py`.
The live verifier uses a test-only Wayland virtual pointer (built with `cc` and
`wayland-scanner`) to check real compositor dismissal and dragging. It restores
preferences, pointer, monitor focus and shortcuts and leaves the island collapsed.
See `review-assets/layout-session-verification.json` for recorded evidence.

The older capsule behavior described below is being replaced according to the
[design guidance](DESIGN.md). The
sequential handoff remains authoritative for completed and remaining scope.

Installed as user-owned Omarchy shell plugins, loaded automatically with the desktop:

- `~/.config/omarchy/plugins/d-flint.osd/`: compact pill, media controls, volume/brightness/status events, battery status and power-source events.
- `~/.config/omarchy/plugins/d-flint.notifications/`: existing notification daemon with a preview forwarded to the island after its delivery/security decisions. Actionable notification cards and history remain available.

Hover to expand; click the pill to pin/unpin it. Clicking an event dismisses it. Media controls follow MPRIS players. Artwork uses local files only. No network polling is added. Animations respect Omarchy's reduced-motion setting. The pill aligns with the top of the bar and does not reserve desktop space. Its input mask covers only the pill.

Press **Super+Alt+I** to toggle the entire island off or on. Hiding also removes pinned panels and suppresses island popups. Pressing the shortcut again restores the compact island without opening a tab. Tab or Shift+Tab moves between available controls when a panel is open; Enter or Space activates one, and Escape closes the island panel. The compact capsule adjusts its width to the clock, media text, and session status, up to the space reserved in the bar; longer text is clipped or scrolls as before.

The clock stays inside the capsule in compact, expanded, and notification states.
Notifications include their app, a wrapped title (up to three lines), and body
(up to six lines), with Open notification and Dismiss actions. Reading time scales
with text length (6–16 seconds minimum, with daemon previews at least 8 seconds),
and hovering or pinning pauses expiry. Opening a preview selects its original
notification for reading; it does not execute the sender's default action.
Pin/Unpin is explicit in the expanded footer. Scripted previews are collapsed
after verification so the capsule never stays pinned open accidentally.

The expanded panel has **Activity** and **Configuration** tabs. Activity shows
the session, media controls, and notifications. Configuration groups island
settings together. Under **Appearance**, choose **Dynamic Island** or **MacBook
notch**. The island has rounded corners; the notch attaches to the top edge
with square top corners and rounded bottom corners. Your choice is saved in
`~/.local/state/omarchy/island.json` and restored across desktop restarts. The
notch covers the middle of the top bar with its own compact content.

Under **Display** in the Configuration tab, choose a connected monitor or
**Follow focused display** (the default). Choosing a monitor keeps the island
there as focus moves elsewhere. If that monitor is disconnected, the island
temporarily follows focus and returns when it reconnects. The choice is saved
alongside the appearance in `~/.local/state/omarchy/island.json`. The selector
also works with Tab and Enter when the panel is open. Left/Right switches tabs
when a tab has keyboard focus. Escape closes the panel; reopening starts on
Activity. Notification expiry pauses while Configuration is open.

The existing desktop pet has a full-screen overlay, so the island uses the overlay layer to stay sharp above it.

## Coding harness status

Both appearances show the harness name and coding-session status in the compact
capsule, including Ready while music is playing. The expanded view adds the
session title above the existing media controls. OSD and
notification previews still temporarily take priority. By default the island
follows the focused display; **Display** can keep it on a chosen monitor.

`AgentStatus.py` combines the existing pinned Codex follower with local adapters
for OpenCode, Command Code and Antigravity. Install the adapters separately from
the desktop plugin:

```bash
python install_harnesses.py
python install.py --restart-shell
```

Installation backs up changed files under `backups/harnesses-*`, preserves other
Antigravity hooks, and adds its own `dynamic-island` hook group. It installs a
global OpenCode plugin and a global Command Code mod. OpenCode 2 is the default;
use `--opencode-version 1` for the older function-plugin API. New Command Code
sessions load the mod automatically. Reload an already running harness if it
does not notice the new integration. Existing pet plugins are preserved.

| Harness | Status source | Coverage |
| --- | --- | --- |
| Codex | Bound local lifecycle log | Working, blocking questions, Ready, Interrupted, Error, Unavailable |
| OpenCode 1 / 2 | Plugin lifecycle events | Work, concurrent permissions/forms, completion, failure, interruption, disconnect |
| Command Code | ModApi event observer | Runs, concurrent questions/permissions, completion, errors, interruption, shutdown |
| Antigravity App / CLI / IDE with hooks support | Global lifecycle hooks | Model start, post-tool activity, stop, background work, errors |
| Hermes Agent | Local active-session registry and gateway status | Open terminal and desktop sessions, aggregate gateway work |
| Other harnesses | Local bridge command | Explicit statuses with a configurable expiry |

Hermes is discovered automatically from `~/.hermes` or the `HERMES_HOME`
available to the shell. Open sessions appear under **Agents**. During a turn,
the gateway's active-work count can light the compact island as **Gateway
work**. That entry represents activity across the gateway. The island reads
runtime status only.

Antigravity has no permission observer in this integration: it installs no
PreToolUse hook and cannot separately indicate permission/question waits. Its
hook-only working snapshots expire after an hour without an event. Finished,
interrupted, error, and inactive snapshots expire after two minutes because the
hooks cannot confirm that a conversation remains open. OpenCode and Command Code send heartbeats
and include their owning process; stale or dead reporters show Unavailable,
never a false Ready. Error/interruption survives a later OpenCode idle event.

Auto mode prefers live work, then the most recent phase change. Heartbeats do
not change selection. Pin an exact provider/session to prevent other sessions
or subagents taking over; a missing pinned session shows Unavailable:

```bash
python ~/.local/share/dynamic-island/AgentStatus.py select --provider opencode --session SESSION_ID
python ~/.local/share/dynamic-island/AgentStatus.py auto
```

The selection is saved locally under `~/.local/state/omarchy/island-agents/selection`
(or `$XDG_STATE_HOME/omarchy/island-agents/selection`). Malformed selection files
show Unavailable rather than silently following another session.

`codex-session.json` retains an optional bound Codex conversation by ID and rollout path.
The agent follower also discovers currently open Codex session logs from local
Codex process descriptors; it does not scan saved session history. `CodexStatus.py` reads lifecycle records
twice a second and bootstraps the current turn. Async questions do not stop
work, and approvals are not inferred from Codex tool calls. The binding may still
be updated to retain an exact conversation and title when it goes offline.
The bound session is shown as offline when no live local `codex` process holds
that exact log open; another Codex session cannot keep it marked Ready. This
Linux `/proc` check requires the shell to be able to inspect the process and
its file descriptors. A manually followed offline session remains visible as
Unavailable until automatic following is restored.

The follower runs as a child of the shell plugin and exits when it unloads.
Adapters save only provider, session ID, status, process ID and timestamps in
per-session atomic files. They do not save prompts, tool arguments, output,
transcript paths, or authentication data. No model requests or network polling
are added. Manually supplied titles and the bound Codex title use plain text.
The IPC `session` field carries the selected provider; `codex` remains an alias
for existing desktop clients.

Other tools can report through the same bridge without a custom island view:

```bash
python ~/.local/share/dynamic-island/AgentStatus.py report --provider my-agent --session my-session --phase working --ttl 90
python ~/.local/share/dynamic-island/AgentStatus.py report --provider my-agent --session my-session --phase ready --ttl 90
```

Send updates before the TTL expires. Supported phases are `working`, `waiting`,
`ready`, `interrupted`, `error`, `inactive`, and `offline`. Provider names use
lowercase letters, digits and hyphens. `--owner-pid` adds process-liveness checks;
`--title` is optional. IDs are hashed for filenames, never treated as paths.

Adapter contracts were checked against OpenCode 2.2.6, Command Code 1.88.5's bundled
ModApi reference, and the official [OpenCode plugin](https://opencode.ai/docs/build/plugins/server/),
[Command Code mod](https://commandcode.ai/docs/mods), and
[Antigravity hook](https://antigravity.google/docs/hooks) documentation.
Antigravity was verified with documented payloads, not a running app session.

Both styles use a graphite glass surface (roughly 75–86% opacity), with compositor blur restricted to
the `dynamic-island` layer. The transparent margins remain clear. The scoped
rule is in `glass.lua`; global blur settings retain your existing terminal look.
`python install.py` installs the update into the user-owned plugin, backs up
the previous files under `backups/`, appends its scoped rule to your Hyprland
appearance configuration, validates it, and hot-reloads the plugin.

Run `python tools/check.py python test_agent_status test_codex_status test_lyrics`
and `node tests/unit/node/test_harnesses.mjs` for lifecycle, malformed input, stale reporters,
session isolation, permission overlap, cleanup, and installer-preservation checks.
`python tools/check_opencode.py` additionally exercises the native OpenCode plugin,
local bridge and live island using an empty temporary session and form. It makes
no model request and deletes its test session and snapshot afterward.

The Wayland window stays at its maximum size while the pill animates inside it. The hub expands over 260 ms and collapses over 220 ms with OutCubic easing and content fades. Panel and compact pill geometry changes take 220 ms. A short hover-exit delay prevents accidental reversals. The transparent space around the pill remains click-through. The glass has a restrained rim and tonal shading. The three-bar activity mark runs during session work or playback and stops when hidden or reduced motion is enabled.

The redesigned expanded panel gives the clock its own header region, separates session status and its wrapped title from the player, and derives height from visible content. With no track, the player is absent. Media includes artwork, title, artist, lyrics and a clear primary play/pause control. Notification actions share equal widths beneath wrapped content. The footer gives pin state a visible selected outline. `PRODUCT.md`, `DESIGN.md` and `.impeccable/design.json` record the product constraints and implemented visual system.

## Source and verification

Editable source lives under [src/](src/). The [install map](tools/layout.py)
keeps the shipped Omarchy layout intact. The customized notification daemon
under [src/notifications/](src/notifications/) installs as `Service.qml` in the
existing notifications plugin. The [clock host](clock-host/) is a separate plugin.

From `dynamic-island/`, run the offline suites:

```bash
python tools/check.py python
python tools/check.py node
python tools/check.py qml
```

Run a narrower suite with `python tools/check.py python test_lyrics test_codex_status`,
`python tools/check.py node test_music_model.mjs`, or `python tools/check.py qml music`.
The Qt checks stage a temporary copy of the shipped plugin. Set `QMLTESTRUNNER`
if the Qt 6 test runner is installed outside the default search paths.

Run `python tools/verify.py` from the desktop session to check compositor
geometry, motion, OSD progress, notification delivery, and DND. This check
restores DND and collapses the island afterward.

Useful commands:

```bash
omarchy-shell island state
omarchy-shell island expand
omarchy-shell island collapse
omarchy-shell island selectTab configuration
omarchy-shell island selectTab activity
omarchy-shell island setStyle notch
omarchy-shell island setStyle island
omarchy-shell island toggleStyle
omarchy-shell island setDisplay follow
omarchy-shell island setDisplay DP-3
omarchy osd -i brightness -p 50
```

## Remove / return to standard desktop overlays

```bash
omarchy plugin disable d-flint.osd
omarchy plugin disable d-flint.notifications
omarchy plugin enable omarchy.osd
omarchy plugin enable omarchy.notifications
omarchy restart shell
```

The user-owned clone directories can remain disabled. Re-enable both clones to restore the island. The scoped blur rule can remain while the plugin is disabled. No extra autostart processes were needed.

Synced lyrics use LRCLIB (https://lrclib.net/docs). A bounded HTTPS lookup sends
only the track title, artist and matches the playback duration, once per track;
results are cached locally under ~/.cache/omarchy/island-lyrics. Browser titles
are normalized, and different recordings or unsynced results are rejected.
The current line follows MPRIS playback position (including seeks and pauses),
scrolls in the compact bar while playing, and appears in the expanded player.
No match or instrumental gap falls back to the title in the compact bar.
The compact capsule remains within the bar's reserved height. Lyrics add no
microphone recording, audio capture, or playback commands.
Run `python tools/check.py python test_lyrics test_codex_status` for parser,
recording matching and session lifecycle coverage.
Run `python tools/check.py qml settings` for preference persistence, clamping, display selection,
disconnect/reconnect fallback, and shortcut handling.
Run `python tools/verify_display.py` in the desktop session for tab navigation,
appearance and monitor selection by keyboard, event expiry while configuring,
monitor placement, saved settings, and tab captures. It temporarily moves
monitor focus and restores the original display choice and focus afterward.
