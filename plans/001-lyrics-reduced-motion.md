# 001 — Respect island reduced motion in lyrics

- **Status**: TODO
- **Commit**: 583b3b0 (working tree clean when planned)
- **Severity**: MEDIUM
- **Category**: Accessibility
- **Estimated scope**: 1 production file(s), existing test fixtures where specified

## Problem

The current implementation needs the behavior described in Target. Current source anchors:

`/home/d-flint/Work/dynamic-island/MusicView.qml:87`

```qml
      highlightMoveDuration: Style.duration(180)
```

## Target

Replace `highlightMoveDuration: Style.duration(180)` with `highlightMoveDuration: view.hub.motionEnabled ? Style.duration(180) : 0`. Keep `highlightMoveVelocity: -1`, currentIndex, timing data and all lyric typography unchanged. The global setting remains respected through hub.motionEnabled and Style.duration; do not reference Style.reduceMotion directly in this view.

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

- **Mechanical**: Add a regression in tests/music/tst_music.qml using its existing hub fixture: with global motion enabled, set hub.motionEnabled=false, change lyricIndex and assert the ListView highlightMoveDuration is 0 and currentIndex updates. Restore true and assert duration 180. Cover a backward seek as well. If the fixture lacks motionEnabled, add it with default false and set it explicitly for this test.
- **Existing suites**, from /home/d-flint/Work/dynamic-island: `node test_island_model.mjs`; `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/qmltestrunner -input tests/layout`; `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/qmltestrunner -input tests/music -import tests/music/imports`; `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/qmltestrunner -input tests/agents -import tests/music/imports`. Run suites relevant to the changed area; record missing runners/imports honestly.
- **Feel check**: Advance lyrics and seek backward with island reduced motion on, then with global reduced motion on: selected text updates immediately without scrolling. With both off, scrolling remains 180ms. Capture a short desktop recording and inspect frame by frame; Qt has no browser DevTools animation panel. Repeat interrupted actions and both reduced-motion settings independently. Do not alter production durations merely to slow a recording.
- **Done when**: Target behavior is implemented, relevant mechanical checks pass, and the visual checks above are recorded or explicitly marked pending desktop access.
