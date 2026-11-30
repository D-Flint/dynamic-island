---
name: Dynamic Island
description: A restrained graphite glass capsule for live desktop activity.
colors:
  ink: "#f0f2f7"
  muted-ink: "#b7bdcb"
  quiet-ink: "#929bab"
  hairline: "rgba(216,223,239,0.141)"
  glass-top: "rgba(32,35,41,0.863)"
  glass-bottom: "rgba(12,14,19,0.753)"
  button-outline: "#777777"
  transport-outline: "#909090"
typography:
  headline:
    fontSize: "18px"
    fontWeight: 700
  notification-title:
    fontSize: "16px"
    fontWeight: 700
    lineHeight: 1.15
  media-title:
    fontSize: "14px"
    fontWeight: 700
  body:
    fontSize: "12px"
    fontWeight: 400
  clock:
    fontSize: "11px"
    fontWeight: 700
  compact:
    fontSize: "10px"
    fontWeight: 400
rounded:
  action: "9px"
  artwork: "10px"
  transport: "12px"
  panel: "22px"
spacing:
  small: "6px"
  action-gap: "8px"
  group: "12px"
  section: "18px"
  inset: "20px"
components:
  action:
    borderColor: "transparent"
    textColor: "{colors.ink}"
    rounded: "{rounded.action}"
    height: "34px"
  transport-primary:
    backgroundColor: "transparent"
    borderColor: "{colors.transport-outline}"
    textColor: "{colors.ink}"
    rounded: "{rounded.transport}"
    width: "44px"
    height: "36px"
---

# Design System: Dynamic Island

## Overview

**Creative North Star: "Quiet live instrument"**

Graphite glass belongs to the desktop surface; bright text carries the information. Precise spacing and independent content regions keep session status, media and events legible at a glance. The capsule grows into its content rather than presenting an empty player.

**Key Characteristics:**
- Centered compact clock with balanced side regions.
- Independent session and media hierarchy.
- A single glass shell with restrained separators.

## Colors

**Current palette direction:** Use only shades of black, white and gray throughout
the island, including its glass background, text, icons, activity indicators,
progress and focus states. Do not inherit a colored theme accent. Use contrast,
opacity and shape to distinguish states while keeping text and controls legible.
This direction supersedes the colored accent and cool-tinted values above; it is implemented in revision 28 as a design preview; detailed verification is deferred.

## Typography

Use the shell's configured Style.font.family throughout. Headline, title and body roles distinguish status from its session title and supporting metadata. Compact labels fit the native bar. Notification titles wrap to three lines and bodies to six; session names and track titles wrap to two lines.

Compact synced lyrics stay on one line at the normal 12px font size. Grow and
shrink the pill to each line's measured width plus artwork, controls, agent
indicator, gaps and padding. Lyrics can exceed the saved compact width limit;
only the display edges bound them. Lines wider than the display retain the
existing marquee. Keep bar height unchanged and do not wrap or shrink lyrics.

## Layout

**Current compact-pill direction:** Each compact pill follows the configured bar
height, staying within its reserved space so it does not overlap windows. Its width
adapts to the length of its content, with 12px of horizontal padding on each
side. Leave 8px between adjacent elements, including icons, buttons and text.
This replaces the fixed Music and Agents widths in the revision 25 preview;
these design decisions are implemented in revision 28 as a design preview.

**Expansion interaction:** Expand the island only as a hover preview. Clicking
the island does not expand it, and volume or brightness adjustments do not
trigger expansion. This supersedes the click-to-open behavior in the earlier
preview and is implemented in revision 28 as a design preview.

**Current expanded-panel direction:** The shared hub is 440px wide in both
appearances. Its height follows the visible content within the display, with
12px of padding on each side. Media appears when a real track exists, and
notification actions share the available width equally.

In the older capsule layout, the clock remains centered, media uses the left region and the harness name plus session status uses the right, including Ready while music plays. Transparent margins remain click-through.

## Elevation & Depth

Both compact and expanded states use a glassy background. A restrained one-pixel rim and compositor-scoped blur define the glass shell. Tonal shading supplies depth without a separate shadow. The Wayland surface retains a fixed maximum geometry during all content transitions.

## Shapes

The small island capsule has semicircular ends; expansion settles into rounded panel corners. Notch mode squares only the top corners and keeps the current capsule or panel radius on the bottom corners. Artwork and actions use smaller radii. No nested panels enclose content.

## Components

Buttons and tabs have transparent backgrounds. Secondary actions sit flat at rest and show a thin outline on hover or keyboard focus. Selection and primary actions use the control accent for their outline. Hardware section tabs keep their outlines to mark the group. Disabled controls stay out of the keyboard path. Switches use an outlined track and a visible thumb. The glass surface, RGB color samples and slider indicators retain their display colors.

The gear opens Settings on the hub surface. Appearance groups shape, position,
compact width and display. Activities groups preference and ordering. Controls
groups the visibility shortcut, reduced motion and timer access. Use flat rows
with one label column, quiet separators and a grayscale selected rim. At narrow
widths, labels stack above their controls and choices wrap. The manual activity
order shows Up and Down actions and keeps keyboard focus on the moved activity.
Display options use plain text. A disconnected saved display shows a fallback
message. All settings share the hub's scroll area and focused controls stay
visible. Choosing a display collapses the capsule on its destination display.
Events pause expiry while Settings is open.

The hub expands over 260 ms and collapses over 220 ms with OutCubic easing.
Panel resizing takes 280 ms with Sine easing softening the start and end of
the geometry change, and compact pill movement takes 220 ms with OutCubic
easing. Content fades in over 180 ms and out over 130 ms with OutCubic
easing.
Keyboard controls settle immediately, and both reduced-motion settings bypass
these transitions. The three-line activity mark animates only during actual work
or playback. Lyrics retain the existing bounded scrolling behavior.

Icons should use subtle animation to acknowledge a click or indicate a relevant
event, such as feedback on the media pause button or a notification bell when a
notification arrives. Keep the motion brief and restrained, and respect reduced
motion settings. This is implemented in revision 28 as a design preview; detailed verification is deferred.

## Do's and Don'ts

- Do reserve clock space before laying out header copy.
- Do derive panel height from visible content.
- Do keep session and media information independently readable.
- Don't show a music placeholder when no track exists.
- Don't execute notification sender actions from the capsule preview.
- Don't animate compositor surface geometry or reserve desktop space.


## Agents — revision 34

Keep activity and shared capacity on one grayscale glass surface. The compact
reading order is state icon, session summary and state, provider/window capacity,
then attention count. Reserve state and attention width before eliding names.
Provider badges are omitted from this pill so only its primary activity animates.

The overview has a header, provider capacity, then flat session rows. Capacity and
sessions scroll independently within bounded regions; capacity has a quiet scroll
track when windows exceed its viewport. Provider headings accept keyboard focus;
arrow keys, Page Up/Down and Home/End scroll capacity. Exact local timestamps use
a short date/time and timezone. Meters and quota labels consistently show remaining capacity. Prefer the
provider-reported remaining percentage; otherwise display 100 minus its reported
used percentage. Preserve the original telemetry and unavailable/expired states.

Selecting a session inspects it. Following and panel pinning remain separate
explicit actions. Detail shows identity, state/action, available metadata, a
shared-capacity summary and an expandable observed timeline. Back restores the
originating row. Session delegates retain identity across telemetry updates;
ordering waits until pointer, scrolling and keyboard interaction leave the list.

Pointer overview/detail navigation uses a 160ms OutCubic opacity entrance from an
already visible value; rapid reversals retarget from the current opacity. Keyboard
and accessible activation are immediate. Overview icons stay static. Working can
animate only in the compact primary icon and inspected detail; waiting/error
settle after one brief reveal. Hidden/reduced-motion surfaces stop their loops.
The compositor window geometry and shaped input masks remain unchanged.
