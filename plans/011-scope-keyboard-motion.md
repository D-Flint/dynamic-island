# 011 — Make keyboard navigation immediate

| Status | Baseline | Severity | Category | Scope |
| --- | --- | --- | --- | --- |
| Implemented | `d147eb4` plus working-tree changes, 18 November 2026 | High | Interaction frequency and interruptibility | `Osd.qml`, `HubSurface.qml`, Qt geometry and live keyboard checks |

## Problem

At `Osd.qml:500` the arrow-key handler requests immediate navigation. `openCategory()` at `Osd.qml:642` clears that request when `keyboardMode` is false. The property starts false and `close()` also sets it false. `Action` sets `keyboardInstant` for Return and Space, whereas accessible activation and compact Alt+Arrow bypass it. When the flag stays true, it also stops unrelated animations such as the compact marquee and status rings.

```qml
  function moveCategoryTab(from, delta) {
    keyboardInstant = true
    if (Commons.I18n.rightToLeft) delta = -delta
    var index = (categoryTabs.model.indexOf(from) + categoryTabs.count + delta) % categoryTabs.count
    openCategory(categoryTabs.model[index])
    Qt.callLater(function() { var tab = categoryTabs.itemAt(index); if (tab) tab.forceActiveFocus() })
  }
```

```qml
  function openCategory(name, preview) {
    if (!keyboardMode) keyboardInstant = false
```

```qml
  readonly property bool motionEnabled: !Style.reduceMotion && !reduceMotion && !keyboardInstant
```

## Target

Keyboard and accessible panel navigation take `0` ms for view and geometry changes. Alt+Left/Right takes `0` ms for compact reordering. Both reduced-motion settings still apply to all motion. Keep the current pointer timings and immediate native bar-panel handoffs. Status animation follows its own visibility and state conditions plus the two persistent motion preferences.

## Repo conventions

Use two-space QML indentation and camelCase. `AgentView.qml:52` and its inspect/back call sites show immediate keyboard and accessible activation. `HubSurface.qml:20` already selects immediate presentation when `motion` is false.

## Steps

1. Read `README.md`, `DESIGN.md`, `HANDOFF.md` and `AGENTS.md`. Recheck `Osd.qml` input handlers and `HubSurface.qml` presentation gating. Keep the current shortcut, which toggles visibility through `keyboard()`.
2. Remove `keyboardInstant` and its resets. Define `motionEnabled: !Style.reduceMotion && !reduceMotion`. Add `instantPanelChange` and `instantCompactChange`, initially false, with `panelMotionEnabled: motionEnabled && !instantPanelChange` and `compactMotionEnabled: motionEnabled && !instantCompactChange`. Add `withoutPanelMotion(change)` and `withoutCompactMotion(change)` that set the relevant flag, run the synchronous callback, then queue the corresponding named reset with `Qt.callLater` in `finally`. Repeated same-turn calls share one reset.
3. Apply `panelMotionEnabled` to `HubSurface.motion` and the outer scroller’s fade and scale. If plan 009 is present, apply it to the body reveal and stop that reveal when the gate is off. If the old `contentSwitch` timer exists, stop and flush it to the current requested view when the panel gate turns off while expanded. Use the same gate for immediate navigation in `onRequestedViewChanged`. Apply `compactMotionEnabled` to cluster placement and compact pill position and width. If plan 010 is present, it owns position settling under this gate. Keep media, status, press feedback, lyrics and progress on the persistent `motionEnabled` gate. Verify that geometry already in flight settles before the scope clears. Use the explicitly presented endpoint or stop the live animation if disabling its `Behavior` leaves stale geometry active.
4. Route `moveCategoryTab` through `withoutPanelMotion` around `openCategory`, keeping right-to-left direction and queued focus. Route Return, Space and accessible activation in inline `Action` and `Control` through `withoutPanelMotion` around `clicked()`. Route Escape, `openBarPanel` and the panel clock’s middle click through it around `close()`. Keep the existing cooldown and queued native-panel IPC. Apply `withoutCompactMotion` to compact Alt+Arrow within its modifier branch and to keyboard or accessible Settings reorder, using the panel scope already set by its `Action`. Keep pointer handlers direct and leave unmodified compact arrows unaccepted.
5. Confirm `openCategory` respects the caller’s motion scope. Update plan 003’s status after this plan covers its verification.

## Boundaries

Keep shortcut bindings, focus policy, accessible names, selected state, drag thresholds, persisted order and visibility semantics. Keep pinned panel and media-control contracts, native bar routing and input regions. Apply project installation and shell restart instructions during implementation.

## Verification

- Run `node tests/unit/node/test_island_model.mjs` and `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic QML_DISABLE_DISK_CACHE=1 /usr/lib/qt6/bin/qmltestrunner -input tests/layout` from the project directory.
- From a pointer-opened panel, focus a tab and try Left/Right and Return/Space with both persistent preferences off. Confirm immediate target content and geometry, selected-tab focus, and correct right-to-left direction when applicable. Check accessible activation and Escape during a pointer opening. Confirm unrelated status and media motion does not restart when it remains eligible after a keypress.
- With two compact activities, use Alt+Left/Right on a focused pill and keyboard-activate a Settings reorder. Verify immediate positions and persisted order, including keyboard input during an in-flight pointer reorder. Try another pointer reorder and check the spring returns. Run `python tests/live_input.py` and `python tests/live_bar_controls.py` for hover, click-through and native panel handoffs.
- Complete when immediate actions reach their endpoints on the first rendered frame and the live pointer paths still pass.
