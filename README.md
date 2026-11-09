# Dynamic Island for this desktop

Installed as user-owned Omarchy shell plugins, loaded automatically with the desktop:

- `~/.config/omarchy/plugins/d-flint.osd/`: compact pill, media controls, volume/brightness/status events, battery status and power-source events.
- `~/.config/omarchy/plugins/d-flint.notifications/`: existing notification daemon with a preview forwarded to the island after its delivery/security decisions. Actionable notification cards and history remain available.

Hover to expand; click the pill to pin/unpin it. Clicking an event dismisses it. Media controls follow MPRIS players. Artwork uses local files only. No network polling is added. Animations respect Omarchy's reduced-motion setting. The pill aligns with the top of the bar and does not reserve desktop space. Its input mask covers only the pill.

Press **Super+Alt+I** to open the island for keyboard use. Tab or Shift+Tab moves between available controls; Enter or Space activates one, and Escape closes the island and returns keyboard focus. The same shortcut also closes it. The compact capsule adjusts its width to the clock, media text, and session status, up to the space reserved in the bar; longer text is clipped or scrolls as before.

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
also works with Tab and Enter through **Super+Alt+I**. Left/Right switches tabs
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
| Other harnesses | Local bridge command | Explicit statuses with a configurable expiry |

Antigravity has no permission observer in this integration: it installs no
PreToolUse hook and cannot separately indicate permission/question waits. Its
hook-only snapshots expire after an hour without an event, so a crashed agent
cannot remain Working indefinitely. OpenCode and Command Code send heartbeats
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

`codex-session.json` still pins the Codex conversation by ID and rollout path;
no other Codex log is discovered. `CodexStatus.py` reads its lifecycle records
twice a second and bootstraps the current turn. Async questions do not stop
work, and approvals are not inferred from Codex tool calls. To bind a different
Codex conversation, update the installed binding's ID, rollout path, and title.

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

Run `python -m unittest -v test_agent_status.py test_codex_status.py test_lyrics.py`
and `node test_harnesses.mjs` for lifecycle, malformed input, stale reporters,
session isolation, permission overlap, cleanup, and installer-preservation checks.
`python check_opencode.py` additionally exercises the native OpenCode plugin,
local bridge and live island using an empty temporary session and form. It makes
no model request and deletes its test session and snapshot afterward.

The Wayland window stays at its maximum size while the pill animates inside it. This avoids per-frame compositor resize negotiations and competing layer animations. Expansion takes 260 ms and collapse 200 ms, with content fades. Content keeps a stable layout and fades between states; a short hover-exit delay prevents accidental transition reversals. The transparent space around the pill remains click-through. The glass has a restrained rim and tonal shading; the three-bar activity mark runs only during real session work (or playback), and stops when hidden or reduced motion is enabled.

The redesigned expanded panel gives the clock its own header region, separates session status and its wrapped title from the player, and derives height from visible content. With no track, the player is absent. Media includes artwork, title, artist, lyrics and a clear primary play/pause control. Notification actions share equal widths beneath wrapped content. The footer gives pin state a visible selected outline. `PRODUCT.md`, `DESIGN.md` and `.impeccable/design.json` record the product constraints and implemented visual system.

## Source

`Osd.qml`, `OsdModel.js` and `i18n/en.json` are the island source. `Notifications.qml` snapshots the customized notification service (installed as `Service.qml`, alongside the clone's other existing files). Packaged Omarchy files were not modified.

## Verify

Run `python /home/d-flint/Work/dynamic-island/verify.py` in the desktop session. This checks that compositor surface geometry stays fixed during expansion and collapse, the pill moves monotonically to its target size, and OSD progress, expiry, notification delivery, and DND still work. It restores DND and collapses the island afterward. All island text is explicitly plain text, including notification content.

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
Run `python -m unittest -v test_lyrics.py test_codex_status.py` for parser,
recording matching and session lifecycle coverage.
Run `node test_display.mjs` for display selection, disconnect/reconnect fallback,
and preference migration and validation.
Run `python verify_display.py` in the desktop session for tab navigation,
appearance and monitor selection by keyboard, event expiry while configuring,
monitor placement, saved settings, and tab captures. It temporarily moves
monitor focus and restores the original display choice and focus afterward.
