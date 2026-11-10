# 006 — Fade pointer-driven agent view changes

- **Status**: TODO
- **Commit**: 583b3b0 (working tree clean when planned)
- **Severity**: LOW
- **Category**: Missed opportunities
- **Estimated scope**: 1 production file(s), existing test fixtures where specified

## Problem

The current implementation needs the behavior described in Target. Current source anchors:

`/home/d-flint/Work/dynamic-island/AgentView.qml:10`

```qml
  readonly property var detail: Island.agentDetail(hub.agentCluster, hub.effectiveAgentKey.split("\0")[0] || "", hub.effectiveAgentKey.split("\0")[1] || "")
  readonly property bool detailing: hub.agentsView === "detail" && !!detail
```
`/home/d-flint/Work/dynamic-island/AgentView.qml:33`

```qml
    IslandButton { id: backButton; objectName: "agentsBack"; hub: view.hub; visible: view.detailing; width: 92; text: hub.tr("allAgents"); onClicked: { hub.agentsView = "list"; Qt.callLater(function() { var row = agentRows.itemAt(0); if (row) row.forceActiveFocus() }) } }
  }

  Column {
    visible: !view.detailing; width: parent.width; spacing: 8
```
`/home/d-flint/Work/dynamic-island/AgentView.qml:48`

```qml
        border.width: activeFocus ? 1 : 0; border.color: view.hub.ink
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: (modelData.name || modelData.providerLabel) + ": " + view.phaseText(modelData) + (modelData.action ? "; " + modelData.action : "")
        function choose() { view.hub.selectAgent(modelData.provider, modelData.sessionId) }
        Accessible.onPressAction: choose()
        Keys.onReturnPressed: choose()
        Keys.onSpacePressed: choose()
```
`/home/d-flint/Work/dynamic-island/AgentView.qml:73`

```qml

  Column {
    visible: view.detailing; width: parent.width; spacing: 12
```

## Target

Add a short opacity entrance to the newly selected list/detail body after pointer navigation; do not crossfade two live accessible trees. Keep existing visibility conditions and data bindings so selection, focus and stale-session handling remain immediate. Give the list and detail Columns ids and an opacity property animated by a retargetable Behavior using Style.duration(160), Easing.OutCubic. A pointer-navigation helper may set a one-shot reveal flag before the existing selection mutation, then release it with Qt.callLater, starting the new visible body at opacity 0 and targeting 1. Every keyboard and Accessible.onPressAction route must bypass this helper and apply immediately. Route backButton pointer clicks and selectedDisconnected pointer activation through the same helper using a local one-shot pointer marker (set by a pointer-only handler on those controls without swallowing events); clear it after use. Do not rely on the sticky global keyboardInstant flag alone to infer input modality. Scope one-shot reveal state to this AgentView and cancel it on hide, hub.motionEnabled=false or a newer navigation. A new body is enabled and focusable immediately. This is an entrance fade, not a delayed state swap or a second copy of agent data.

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

- **Mechanical**: Extend tests/agents/tst_agents.qml for pointer vs keyboard selection, rapid back/forward, disappearing selected sessions and motion=false. Assert correct detail immediately and final opacity 1. Preserve the existing focusDetail call timing. Use the agents QML suite. Inspect the exact fixture before edits; add motionEnabled if required rather than importing production shell services into tests.
- **Existing suites**, from /home/d-flint/Work/dynamic-island: `node test_island_model.mjs`; `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/qmltestrunner -input tests/layout`; `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/qmltestrunner -input tests/music -import tests/music/imports`; `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/qmltestrunner -input tests/agents -import tests/music/imports`. Run suites relevant to the changed area; record missing runners/imports honestly.
- **Feel check**: Pointer list/detail switches have a restrained 160ms reveal with no double text or blank delayed layout. Keyboard/accessible navigation is immediate. Rapid switching always ends at opacity 1; disabled motion leaves content visible. Capture a short desktop recording and inspect frame by frame; Qt has no browser DevTools animation panel. Repeat interrupted actions and both reduced-motion settings independently. Do not alter production durations merely to slow a recording.
- **Done when**: Target behavior is implemented, relevant mechanical checks pass, and the visual checks above are recorded or explicitly marked pending desktop access.
