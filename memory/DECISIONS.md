# Decisions

## 2026-12-05 — Use F19 instead of F23 for the GA403UV brightness-down remap

XKB's `inet` symbols map `<FK23>` (`F23`) to `XF86TouchpadOff`, which triggers Omarchy's default touchpad-disable binding instead of the user's `F23` keyboard-brightness-down binding. [The device-specific hwdb entry](../src/hardware/90-island-ga403uv-keyboard.hwdb) and [hardware guide](../HARDWARE.md) now map `0xff3100c5` to `f19` (which XKB keeps as `F19` with no `XF86*` alias) while retaining `f24` on `0xff3100c4` and leaving `XF86TouchpadToggle` intact for `Fn+F10`.

## 2026-12-02 — Own canonical active-view routing and close protection in HubTransitions

Extending `2026-11-30 — Keep shared hub lifetime and focus effects distinct` and
`2026-11-28 — Keep hover dismissal independent of keyboard focus`,
[HubTransitions.qml](../src/shell/HubTransitions.qml) retains the four distinct
lifetime modes (`Closed`, `Preview`, `FocusedPreview`, `Explicit`) and now also
owns the canonical `activeView`, `lastActivityCategory`, latched `hovered`
occupancy, and internal `closeProtected` enforcement inside `close()` (emitting
a pre-collapse `closing()` signal before clearing state).
[Osd.qml](../src/shell/Osd.qml) retains hit geometry, `HubSurface` morph
animations, `panelScroll`, and Wayland/Qt keyboard focus ownership, and derives
read-only compatibility properties for `ShellIpc.state()` and child panels
instead of maintaining overlapping view booleans.

## 2026-11-30 — Keep shared hub lifetime and focus effects distinct

The [hub transition module](../src/shell/HubTransitions.qml) represents a
closed hub, hover preview, focused hover preview, and explicit open as distinct
modes. [Osd.qml](../src/shell/Osd.qml) still owns hit geometry, surface effects
and actual focus. Moving outputs cancels pending pointer-based previews.
Display confirmation can hold the hub open while its output changes.

## 2026-11-30 — Use keyboard-only readback for RGB writes

The [keyboard transaction](../src/hardware/Hardware.py) verifies the
device it backed up under the write lock shared with Fn controls. The [view](../src/hardware/HardwareView.qml)
merges keyboard state into its broader snapshot so other Hardware drafts and
values survive RGB writes. Full status supplies the initial view. The Fans
section owns periodic sensor demand.

## 2026-11-30 — Share process traversal across both Codex liveness rules

Keep exact-inode liveness for a bound session and path eligibility for
discovery in the same [scan](../src/agents/CodexStatus.py). These rules can
classify the same descriptor differently. The follower shares enumeration
and handles a missing or malformed binding while preserving automatic discovery.

## 2026-11-30 — Separate Agents countdown time from session projection

Own report selection in the [Agents projection](../src/shell/IslandModel.js).
The [shell](../src/shell/Osd.qml) uses the latest elapsed reset as the clock
dependency of the projected cluster, so countdown text can continue ticking
while session rows remain stable. Rechecking wall time in both directions
covers clock changes.

## 2026-11-30 — Keep notification history separate from live presentation

The [notification daemon](../src/notifications/Notifications.qml) owns
admission, retention, and redaction. The [island](../src/shell/Osd.qml) merges
redacted history with its local queue and saved read flags. A coalesced daemon
signal covers quiet-only and restored history. The island retains a one-shot
startup retry, an explicit refresh when opening history, and a deadline for
local row expiry. History reconciliation can run without presenting a preview.

## 2026-11-30 — Remap the built-in ASUS brightness keys before Hyprland

The ASUS HID driver consumes the original brightness keys while applying
native levels. The [device-specific hwdb entry](../src/hardware/90-island-ga403uv-keyboard.hwdb)
maps the two vendor scancodes to F23 and F24 so the existing Static RGB path
can handle them. This keeps the kernel driver loaded for other hardware
features and preserves native brightness steps for animations.

## 2026-11-30 — Scale the Static color while keeping native levels for animations

The ASUS keyboard exposes three lit levels. The
[Hardware bridge](../src/hardware/Hardware.py) scales Static RGB bytes at
High for finer increments, preserves the original color at Off, and writes the
requested color and percentage atomically after verified readback. The stored
values apply only while the full ASUS lighting state agrees. For legacy or
external settings, the [view](../src/hardware/HardwareView.qml) displays the
raw color with the native level translated to 0%, 33%, 67%, or 100%, and keeps that
level until a percentage is chosen. Switching to an animation sends the
unscaled color and rounds the percentage to the nearest native level.

## 2026-11-28 — Keep hover dismissal independent of keyboard focus

Clicking a header control can give the hub focus for editing while the original
hover preview still owns pointer-leave dismissal. Explicit opens and active
display confirmation own their lifetime. Output changes end a hover preview
because its pointer coordinates came from the previous output.
[Hub state and focus](../src/shell/Osd.qml).

## 2026-11-28 — Layer verified display changes over existing Hyprland rules

[DisplayRules.lua](../src/display/DisplayRules.lua) captures evaluated
`hl.monitor` calls, including selector precedence and same-selector updates.
Replaying a matching rule keeps mode, refresh, scale, mirroring and color
options when the island changes power, coordinates, or orientation.
[DisplayController.py](../src/display/DisplayController.py) runs per compositor
instance so removal of the island's Wayland output and shell restarts cannot
interrupt the confirmation timeout. The per-instance Lua overlays are discarded
on logout. The atomic JSON store holds confirmed hardware identities and
overrides. Temporary recovery, closed-lid behavior, and unconfirmed previews
stay out of this file.

## 2026-11-26 — Address the Slash light through its own ASUS interface

[Hardware.py](../src/hardware/Hardware.py) discovers the GA403UV lid light by
the 193b device prefix and typed Slash properties. Shell requests name one
property per write, so stale panel state cannot replace another setting. The
[view](../src/hardware/HardwareView.qml) commits a brightness drag on release
and uses ASUS readback to update that section without discarding fan edits.

## 2026-11-26 — Read Hermes runtime status from the island

The [Hermes reader](../src/agents/HermesStatus.py) discovers open chats from the
active-session registry and verifies their owning process. Reading those records
works for sessions already open when the island starts. An open lease identifies
the chat. The gateway's work count covers the whole gateway and appears as one
activity entry. The reader uses the shell's `HERMES_HOME` or `~/.hermes` and has
no dependency on Hermes plugins, session history, or model requests.

## 2026-12-01 — Use static chevrons as Audio scroll hints

The [Audio picker](../src/audio/AudioPresetView.qml) gives each chevron a
gutter outside the fade so moving names and selection outlines stay clear of
the hints. The carousel takes wheel and drag input across the full row. Each
preset retains its existing keyboard stop.

## 2026-11-25 — Use three equally spaced slots for the Audio picker

The [carousel](../src/audio/AudioPresetView.qml) keeps its position in slot
units so the centered preset survives resizing. Buttons fade out as their
centers reach the viewport edges. The Qt Quick alpha mask feathers the text
and outlines over the existing glass. One accessible tab stop per saved
preset stays available throughout scrolling.

## 2026-11-25 — Apply the centered Audio preset after scrolling settles

The [carousel](../src/audio/AudioPresetView.qml) uses one period of measured
button widths for wrapping. Copies fill the sides of the strip while each
preset keeps one accessible keyboard stop. Presets switch only after motion
settles, since loading each passing preset would change live audio. An in-flight
apply finishes before the latest queued choice is sent. The outline follows
EasyEffects readback, and brief switches keep the panel geometry stable.

## 2026-11-24 — Use EasyEffects output socket commands for the Audio picker

[The preset helper](../src/audio/EasyEffectsPresets.py) uses the EasyEffects 8.3
local socket and addresses the output pipeline in both the load and readback
commands. Presets can share a name across input and output. The
[picker](../src/audio/AudioPresetView.qml) refreshes when opened, launches
EasyEffects in service mode on demand and renders the preset reported by
readback. Readback timeouts keep the last confirmed selection visible.

## 2026-11-20 — Open notification app groups only on request

[Notification history](../src/notifications/NotificationView.qml) remembers
which groups the user opens for the life of the shell. Urgent arrivals respect
that choice. Collapsed app headers still show their attention counts.

## 2026-11-20 — Put app context on notification group headers

[Notification history](../src/notifications/NotificationView.qml) puts app
identity and counts on the group header, leaving titles and timestamps easy to
scan in the child rows. Group identity uses the raw source so an app matching
the translated fallback label keeps a separate group. The active urgent alert
can reopen its group when history opens to keep acknowledgement available.

## 2026-11-20 — Keep secondary island controls flat at rest

Reserve resting outlines for selected controls, primary actions, and the
paired Hardware tabs. Secondary actions use their text or icon at rest and
an outline on hover or keyboard focus. This preserves emphasis where it
helps the user read the current state. See the [design guidance](../DESIGN.md)
and [shared button](../src/shell/IslandButton.qml).

## 2026-11-20 — Use outlines to show button states throughout the island

Buttons keep the island glass visible. Gray outlines mark their boundaries.
Selection and primary actions use brighter outlines, and keyboard focus uses
the brightest outline. The settings switch also uses thumb position to show
its state. RGB samples and slider markers retain their colors because those
colors carry the control values. See [DESIGN.md](../DESIGN.md) and the
[shared button](../src/shell/IslandButton.qml).

## 2026-11-20 — Make notification history scannable before expanding a message

[NotificationView.qml](../src/notifications/NotificationView.qml) uses a
compact row with app, time, title and status. It expands one message at a time
for the body and actions. Opening history makes the active urgent alert's
actions available immediately when the filter includes it. Stable row identities
keep the active message and keyboard focus in place as new notifications arrive.

## 2026-11-20 — Keep common keyboard lighting controls visible

[HardwareView.qml](../src/hardware/HardwareView.qml) shows the active effect,
brightness, and preset swatches on the overview. The effect selector reveals
choices inline. **Edit color** expands the graphical picker and exact controls
for one color at a time. This keeps common edits one click away and lets
custom editing use the existing focus, scroll, and live-write handling.

## 2026-11-19 — Keep 10-second jumps within the current track

[MusicView.qml](../src/music/MusicView.qml) clamps jump targets to the track
duration and uses the same absolute-position request as the scrubber. This
avoids the relative seek behavior that advances to the next track when a jump
would pass the end. Quick presses add to the pending position until the player
confirms it or the preview times out. See the [MPRIS player specification](https://specifications.freedesktop.org/mpris/latest/Player_Interface.html).

## 2026-11-19 — Keep the keyboard color picker inside the Hardware panel

[KeyboardColorPicker.qml](../src/hardware/KeyboardColorPicker.qml) places the
color spectrum and saturation/brightness area inside the focus-managed island.
The color samples are the picker data and the surrounding controls use the
island's grayscale palette. [HardwareView.qml](../src/hardware/HardwareView.qml)
uses the existing live queue for color changes. Reset uses the island's
existing defaults of primary red and secondary black and targets the selected
color independently.

## 2026-11-19 — Organize sources by feature and preserve the installed layout

The editor-facing layout puts each panel, helper, or model beside its feature. The shared shell wiring stays in [src/shell/Osd.qml](../src/shell/Osd.qml). It coordinates interactions that cross panels and display windows.

The [install manifest](../tools/layout.py) preserves QML sibling resolution, helper entry points, logos, translations, and existing plugin paths. Qt Quick checks stage the same layout in a temporary directory. The separate [clock host](../clock-host/) keeps its own manifest, and the notifications service continues to install as `Service.qml` in its existing plugin.

## 2026-11-19 — Keep current memory short and preserve the evidence trail

[CURRENT.md](CURRENT.md) summarizes what an agent needs to resume work. [CHANGELOG.md](CHANGELOG.md) and [HANDOFF.md](HANDOFF.md) retain earlier results and deployment details. The [file tree](../FILE_TREE.md) is the source locator and should change when ownership or paths change.
