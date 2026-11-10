# 005 — Preserve disappearing pills through their exit fade

- **Status**: TODO
- **Commit**: 583b3b0 (working tree clean when planned)
- **Severity**: LOW
- **Category**: Interruptibility
- **Estimated scope**: 1 production file(s), existing test fixtures where specified

## Problem

The current implementation needs the behavior described in Target. Current source anchors:

`/home/d-flint/Work/dynamic-island/Osd.qml:1117`

```qml
  component CompactPill: Rectangle {
    id: pill
    property string kind: ""
    property string accessibleName: kind
    property color accentColor: root.accent
    property real dragOffset: 0
    property bool participating: true
    visible: participating
    enabled: participating
    opacity: participating ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: root.motionEnabled ? Style.duration(160) : 0; easing.type: Easing.OutCubic } }
    signal clicked()
    x: root.clusterModel.positions[kind] || 0
    width: root.clusterModel.widths[kind] || 36
    height: root.compactPillHeight; radius: height / 2
    topLeftRadius: root.notch ? 0 : radius; topRightRadius: topLeftRadius
```
`/home/d-flint/Work/dynamic-island/Osd.qml:735`

```qml
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.panelOpen ? (root.focusPrimed ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive) : WlrKeyboardFocus.None
    mask: Region {
      Region { item: !root.expandedAny && clockPill.visible ? clockPill : null }
      Region { item: !root.expandedAny && eventPill.visible ? eventPill : null }
      Region { item: !root.expandedAny && notificationPill.visible ? notificationPill : null }
      Region { item: !root.expandedAny && musicPill.visible ? musicPill : null }
      Region { item: !root.expandedAny && agentPill.visible ? agentPill : null }
      Region { item: !root.expandedAny && timerPill.visible ? timerPill : null }
      Region { item: !root.expandedAny && overflowPill.visible ? overflowPill : null }
      Region { item: panel.visible ? panel : null }
    }
    HyprlandFocusGrab { id: focusGrab; windows: [window]; onCleared: if (root.expandedAny) root.close() }

```

## Target

The existing `visible: participating` prevents the 160ms opacity exit from rendering. Preserve the last participating geometry for a departing pill. Add cached local x/width and cached cluster x/width values while participating, updating after layout bindings settle with Qt.callLater and only if still participating. On departure, use those cached values until opacity reaches 0. Set visible to `participating || opacity > 0`; keep enabled bound to participating. Include the cached old cluster-to-window offset when calculating local x so cluster recentering does not teleport the exiting pill. Use the existing OutCubic opacity Behavior at Style.duration(160) when root.motionEnabled, 0 otherwise. Reappearance must retarget from current opacity without an animation restart. Keep the Wayland window allocation fixed. Do not retain a departing pill in the input Region: gate every compact Region item with that pill's participating flag as well as existing expansion/visibility conditions. Preserve normal live geometry for participating pills and clear stale caches after departure. This plan deliberately permits small local geometry properties and mask edits.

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

- **Mechanical**: Add a real component lifecycle regression if the CompactPill can be exercised through existing layout harnesses; otherwise record desktop evidence. Check music becoming inactive, an OSD expiring and a transient notification expiring, including narrow layouts and edge placements. Verify expired surfaces receive no pointer or keyboard input during the visual fade. Test reappearance within 160ms and reduced motion toggled during exit. Never claim this fixed solely from the visible expression.
- **Existing suites**, from /home/d-flint/Work/dynamic-island: `node test_island_model.mjs`; `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/qmltestrunner -input tests/layout`; `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/qmltestrunner -input tests/music -import tests/music/imports`; `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/qmltestrunner -input tests/agents -import tests/music/imports`. Run suites relevant to the changed area; record missing runners/imports honestly.
- **Feel check**: Record an exit and inspect frame by frame: the old pill fades at its old window position and width, adjacent live pills can move, and no old pill flashes at x=0 or width=36. Reappearance reverses the fade. Transparent/expired areas remain click-through. Capture a short desktop recording and inspect frame by frame; Qt has no browser DevTools animation panel. Repeat interrupted actions and both reduced-motion settings independently. Do not alter production durations merely to slow a recording.
- **Done when**: Target behavior is implemented, relevant mechanical checks pass, and the visual checks above are recorded or explicitly marked pending desktop access.
