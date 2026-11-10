# 007 — Fade in newly loaded local artwork

- **Status**: TODO
- **Commit**: 583b3b0 (working tree clean when planned)
- **Severity**: LOW
- **Category**: Missed opportunities
- **Estimated scope**: 1 production file(s), existing test fixtures where specified

## Problem

The current implementation needs the behavior described in Target. Current source anchors:

`/home/d-flint/Work/dynamic-island/MusicView.qml:19`

```qml
      width: Math.min(120, view.width * 0.34); height: width; radius: 16
      color: "#1c1c1c"; clip: true
      Image {
        id: art
        anchors.fill: parent
        source: view.hub.player && /^file:/.test(view.hub.player.trackArtUrl) ? view.hub.player.trackArtUrl : ""
        fillMode: Image.PreserveAspectCrop; asynchronous: true
      }
      Caption { anchors.centerIn: parent; text: "󰝚"; font.pixelSize: 34; color: view.accent; visible: art.status !== Image.Ready }
```

## Target

Keep the existing asynchronous local-file Image and its source restriction. Add `opacity: status === Image.Ready ? 1 : 0` and a Behavior on opacity: NumberAnimation duration `view.hub.motionEnabled && art.status === Image.Ready ? Style.duration(160) : 0`, easing.type Easing.OutCubic. Remove old artwork immediately on Loading/Null/Error; fade in only after Ready. Preserve the existing placeholder until the new image is ready; do not add remote loading or a second retained image buffer. This implements a readiness fade rather than overlapping stale and current tracks. Do not change compact or continuity artwork in Osd.qml: they already take part in the shell morph.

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

- **Mechanical**: Use existing local artwork fixtures in the music QML test suite if available. Check ready, missing, invalid and rapidly replaced local URLs, then motion=false. Assert placeholder visibility, final opacity and unchanged file-only source filtering. A static synchronous tiny fixture may not expose Loading; retain a live visual check for asynchronous transitions.
- **Existing suites**, from /home/d-flint/Work/dynamic-island: `node test_island_model.mjs`; `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/qmltestrunner -input tests/layout`; `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/qmltestrunner -input tests/music -import tests/music/imports`; `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/qmltestrunner -input tests/agents -import tests/music/imports`. Run suites relevant to the changed area; record missing runners/imports honestly.
- **Feel check**: Switch tracks with different local images: new artwork reveals over 160ms after readiness, with no stale image from an older request. Missing art retains the music placeholder. Reduced motion shows the ready image immediately. Capture a short desktop recording and inspect frame by frame; Qt has no browser DevTools animation panel. Repeat interrupted actions and both reduced-motion settings independently. Do not alter production durations merely to slow a recording.
- **Done when**: Target behavior is implemented, relevant mechanical checks pass, and the visual checks above are recorded or explicitly marked pending desktop access.
