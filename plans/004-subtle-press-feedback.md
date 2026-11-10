# 004 — Soften button press feedback

- **Status**: TODO
- **Commit**: 583b3b0 (working tree clean when planned)
- **Severity**: MEDIUM
- **Category**: Physicality & origin
- **Estimated scope**: 2 production file(s), existing test fixtures where specified

## Problem

The current implementation needs the behavior described in Target. Current source anchors:

`/home/d-flint/Work/dynamic-island/IslandButton.qml:40`

```qml
    scale: pointer.pressed && button.hub.motionEnabled ? 0.88 : 1
    Behavior on scale { NumberAnimation { duration: button.hub.motionEnabled ? Style.duration(100) : 0; easing.type: Easing.OutCubic } }
```
`/home/d-flint/Work/dynamic-island/Osd.qml:1223`

```qml
    Label { anchors.centerIn: parent; text: parent.text; color: parent.primary ? "#181818" : root.ink; font.pixelSize: 18; scale: pointer.pressed && root.motionEnabled ? 0.88 : 1
      Behavior on scale { NumberAnimation { duration: root.motionEnabled ? Style.duration(100) : 0; easing.type: Easing.OutCubic } } }
```

## Target

In IslandButton caption scale and inline Control label scale replace pressed scale 0.88 with 0.97. Use `Style.duration(160)` for each scale Behavior when its existing motion gate is true, otherwise 0; retain Easing.OutCubic, the established project easing. Keep feedback on the caption/icon rather than scaling the hit target. Keep keyboard activation immediate and accessible activation unchanged.

## Repo conventions to follow

Use two-space QML indentation, camelCase properties, Qt Quick Behaviors and Style.duration. Osd.qml:931 provides the established exemplar: `Behavior on opacity { NumberAnimation { duration: root.motionEnabled ? Style.duration(root.contentReady ? 160 : 80) : 0; easing.type: Easing.OutCubic } }`. Hub motionEnabled combines global reduced motion, island reduced motion and keyboardInstant. Keep the deliberate HubSurface spring configuration and fixed Wayland window geometry. This is Qt Quick, not CSS; retain the project's documented OutCubic rather than introducing web easing tokens.

## Steps

1. Read README.md, DESIGN.md and any applicable AGENTS.md under /home/d-flint/Work/dynamic-island. Confirm the anchored excerpts still match. Earlier plans may change neighboring lines; locate by code, not line number alone.
2. Apply the exact Target changes only in the cited production components. Preserve all non-motion behavior.
3. Perform the mechanical checks below and the feel check. Report missing desktop access or external shell dependencies as unverified, never as passed.
4. Update this plan to DONE only after implementation and its required checks; link any recorded evidence in plans/README.md.

## Boundaries

- No dependencies, palette changes, layout redesign, agent lifecycle changes, new network requests or compositor geometry animation.
- Do not edit source snapshots, backups, second-brain daily/inbox files, external shell files or desktop configuration.
- Do not install or hot-reload solely to run tests; report if desktop verification requires a separate installation action.
- If implementation differs materially from the anchored source beyond earlier listed plans, stop and report drift.
- Optional plans 006 and 007 must not delay interactions or introduce animations on keyboard navigation.

## Verification

- **Mechanical**: Review the diff for exactly two scale targets and two durations. Exercise MusicView play/pause, TimerCompact pause/resume and inline controls. No new tests required for this reversible visual tuning. Run existing music and agents QML suites to check shared-control compatibility.
- **Existing suites**, from /home/d-flint/Work/dynamic-island: `node test_island_model.mjs`; `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/qmltestrunner -input tests/layout`; `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/qmltestrunner -input tests/music -import tests/music/imports`; `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/qmltestrunner -input tests/agents -import tests/music/imports`. Run suites relevant to the changed area; record missing runners/imports honestly.
- **Feel check**: Press, hold, release and cancel a press: labels compress subtly to 97%, return to 1, and never change hit-target geometry. Repeat rapidly to check retargeting. Both reduced-motion settings suppress scale motion. Capture a short desktop recording and inspect frame by frame; Qt has no browser DevTools animation panel. Repeat interrupted actions and both reduced-motion settings independently. Do not alter production durations merely to slow a recording.
- **Done when**: Target behavior is implemented, relevant mechanical checks pass, and the visual checks above are recorded or explicitly marked pending desktop access.
