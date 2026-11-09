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
  transport-primary: "#e1e5ed"
  transport-ink: "#151820"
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
    textColor: "{colors.ink}"
    rounded: "{rounded.action}"
    height: "34px"
  transport-primary:
    backgroundColor: "{colors.transport-primary}"
    textColor: "{colors.transport-ink}"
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

Cool graphite supports pale text. The shell's live theme accent is inherited through Commons.Color.accent and reserved for activity, event icons, progress and transport focus. Muted ink supports readable secondary copy; quiet ink is used only for small attribution. QML stores translucent colors in ARGB notation; frontmatter converts these to CSS rgba without changing their meaning.

## Typography

Use the shell's configured Style.font.family throughout. Headline, title and body roles distinguish status from its session title and supporting metadata. Compact labels fit the native bar. Notification titles wrap to three lines and bodies to six; session names and track titles wrap to two lines.

## Layout

Expanded width is capped at 380px and shrinks to screen width minus 32px. The header reserves independent clock space. Body starts at 54px with 20px horizontal insets; height follows visible content. Idle state contains session information and utility actions; media appears only when a real track exists. Notification actions share the available width equally.

Compact height follows the shell bar, including its 24px configuration. The clock remains centered, media uses the left region and the harness name plus session status uses the right, including Ready while music plays. Transparent margins remain click-through.

## Elevation & Depth

A restrained one-pixel rim and compositor-scoped blur define the glass shell. Tonal shading supplies depth without a separate shadow. The Wayland surface retains a fixed maximum geometry during all content transitions.

## Shapes

The small island capsule has semicircular ends; expansion settles into rounded panel corners. Notch mode squares only the top corners and keeps the current capsule or panel radius on the bottom corners. Artwork and actions use smaller radii. No nested panels enclose content.

## Components

Actions use a quiet translucent fill, stronger on hover; pinned state has a visible selected rim. Focus is an explicit bright outline. Transport has a light primary play/pause button and quiet secondary controls. Disabled controls retain visible boundaries and do not enter the keyboard path.

The expanded body starts with Activity and Configuration tabs, using the same
selected rim and focus treatment as existing actions. Activity holds live events,
session status and media, with Pin/Unpin in its footer. Configuration groups
labeled Appearance choices above the Display selector. Tabs expose their selected
state to accessibility and support Left/Right keys; closing resets to Activity.
A radio indicator and selected rim mark the saved display choice. Connected
monitor names use plain text and elide inside each option; the current choice
wraps above them. Long display lists scroll within the existing surface, with
focused options kept visible. Choosing an option collapses the capsule on its
destination display. Events pause expiry while Configuration is open.

Expansion takes 260ms and collapse 200ms with OutCubic easing. Content fades with shorter exits. The three-line activity mark animates only during actual work or playback, with all timing routed through Style.duration for reduced motion. Lyrics retain the existing bounded scrolling behavior.

## Do's and Don'ts

- Do reserve clock space before laying out header copy.
- Do derive panel height from visible content.
- Do keep session and media information independently readable.
- Don't show a music placeholder when no track exists.
- Don't execute notification sender actions from the capsule preview.
- Don't animate compositor surface geometry or reserve desktop space.
