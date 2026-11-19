# 002 — Respect island reduced motion in OSD progress

| Status | Baseline | Severity | Category | Scope |
| --- | --- | --- | --- | --- |
| Implemented | `d147eb4` plus working-tree changes, 18 November 2026 | Medium | Accessibility and retargeting | Inline `ProgressBar` in `Osd.qml` |

## Problem

The compact and expanded OSD meters use one inline component. At `Osd.qml:1335` its animation follows only `Style.duration`. The island preference can leave brightness and volume fills animated. The behavior also interpolates changes in the available bar width when the compact surface resizes.

```qml
  component ProgressBar: Rectangle {
    property real value: 0
    property color accentColor: root.accent
    width: parent ? parent.width : 100
    height: 4; radius: height / 2; color: "#2ad4d4d4"
    Rectangle { width: parent.width * Math.max(0, Math.min(1, parent.value)); height: parent.height; radius: parent.radius; color: parent.accentColor
      Behavior on width { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } } }
  }
```

## Target

Interpolate the clamped progress fraction from the currently displayed fraction over `Style.duration(140)` with `Easing.OutCubic`. The fill rectangle uses `parent.width * shownValue` immediately as the container changes size. The first visible value and updates with either reduced-motion setting use the target fraction directly. Turning on reduced motion settles a running interpolation immediately.

## Repo conventions

Use two-space QML indentation, camelCase and `Style.duration`. Follow the explicit stop and settle pattern in `AgentView.qml:52–61`. Use the root motion gate, which plan 011 reduces to the two persistent motion preferences.

## Steps

1. Read `README.md`, `DESIGN.md`, `HANDOFF.md` and `AGENTS.md`. Confirm both call sites in `Osd.qml:872` and `Osd.qml:1119` still use the inline `ProgressBar`.
2. Give the component an ID, a `targetValue` clamped to `[0, 1]`, a real `shownValue` initialized when the component completes, and a `motionEnabled` binding to `root.motionEnabled`. Remove the width Behavior. Bind the fill width to `parent.width * shownValue`.
3. Give the meter a `NumberAnimation` targeting `shownValue`, with `duration: Style.duration(140)` and `easing.type: Easing.OutCubic`. On a visible target change with motion enabled, stop any running animation, set `from` to `shownValue` and `to` to `targetValue`, and start. When hidden, becoming visible, or disabling motion, stop and set `shownValue = targetValue`. Settle before the first animated update. Keep existing handling of the negative unavailable sentinel at each call site.

## Boundaries

Keep the OSD numeric value, colors, clamping, expiry and DND behavior. Playback seek and provider quota meters use their own rendering and timing. Apply project installation and shell restart instructions during implementation.

## Verification

- Run `node tests/unit/node/test_island_model.mjs` and `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic QML_DISABLE_DISK_CACHE=1 /usr/lib/qt6/bin/qmltestrunner -input tests/layout` from the project directory. These suites cover the model and shared surface. Verify the OSD fill live.
- Use the existing `osd show` IPC with synthetic values `0`, `20`, `90`, `35`, and `100`, using the `value` and `max` payload and an empty or omitted `message`. Check the first value, repeat updates within 140 ms, reverse direction, and resize the containing pill while the fill is moving. Record both compact and expanded results frame by frame. The animation starts at the displayed fraction and the fill stays proportional to its current container width. Repeat with island and global reduced motion separately and toggle each setting mid-update. Check transient expiry and restore preferences.
