# 003 — Make keyboard pill reordering immediate

- **Status**: Superseded by [011 — Make keyboard navigation immediate](011-scope-keyboard-motion.md)
- **Commit**: 583b3b0 (working tree clean when planned)
- **Severity**: MEDIUM
- **Category**: Purpose & frequency
- **Estimated scope**: 1 production file(s), existing test fixtures where specified

## Problem

The current implementation needs the behavior described in Target. Current source anchors:

`/home/d-flint/Work/dynamic-island/Osd.qml:1136`

```qml
    activeFocusOnTab: true
    Accessible.role: Accessible.Button; Accessible.name: accessibleName
    Accessible.description: strings.t("reorderHelp")
    Accessible.onPressAction: clicked()
    Keys.onReturnPressed: clicked()
    Keys.onSpacePressed: clicked()
```

## Target

In CompactPill Keys.onLeftPressed and Keys.onRightPressed, inside the AltModifier branch set `root.keyboardInstant = true` before root.moveCategory(kind, -1 or 1). Preserve event.accepted=false for other arrows. Keep pointer onPressed resetting keyboardInstant=false, so drag reordering still uses the existing springs. Do not change moveCategory itself because it also serves pointer actions.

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

- **Mechanical**: Check both key directions, repeated keypresses, focus retention and unchanged persistence. Extend an existing layout interaction test only if it can exercise the real CompactPill key handlers; do not create a model-only test for UI animation. Run node test_island_model.mjs and existing layout QML tests.
- **Existing suites**, from /home/d-flint/Work/dynamic-island: `node test_island_model.mjs`; `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/qmltestrunner -input tests/layout`; `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/qmltestrunner -input tests/music -import tests/music/imports`; `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/qmltestrunner -input tests/agents -import tests/music/imports`. Run suites relevant to the changed area; record missing runners/imports honestly.
- **Feel check**: Use Alt+Left/Right repeatedly on a focused pill: positions settle immediately. Then drag the pill: its normal spring motion returns. Unmodified arrows still propagate. Capture a short desktop recording and inspect frame by frame; Qt has no browser DevTools animation panel. Repeat interrupted actions and both reduced-motion settings independently. Do not alter production durations merely to slow a recording.
- **Done when**: Target behavior is implemented, relevant mechanical checks pass, and the visual checks above are recorded or explicitly marked pending desktop access.
