# 009 — Switch the panel body immediately

| Status | Baseline | Severity | Category | Scope |
| --- | --- | --- | --- | --- |
| Implemented | `d147eb4` plus working-tree changes, 18 November 2026 | High | Interruptibility | `Osd.qml` and live interaction checks |

## Problem

In `Osd.qml:515`, selection changes fade the entire scroller, including the desktop controls and tabs. The selected view and its scroll reset wait for the timer at `Osd.qml:537`. Every new request restarts the wait. The panel width already follows `requestedView` at `Osd.qml:993`, so a new width can start moving around the old view.

```qml
  onRequestedViewChanged: {
    contentReady = false
    if (expandedAny && motionEnabled) contentSwitch.restart()
    else { contentSwitch.stop(); contentView = requestedView; contentReady = expandedAny }
  }
```

```qml
  Timer { id: contentSwitch; interval: 100; onTriggered: { root.contentView = root.requestedView; panelScroll.contentY = 0; root.contentReady = true } }
```

The whole scroller also scales with the fade at `Osd.qml:1021`.

```qml
        opacity: root.contentReady && root.expandedAny ? 1 : 0
        scale: root.motionEnabled ? 0.98 + 0.02 * opacity : 1
        transformOrigin: Item.Top
        Behavior on opacity { NumberAnimation { duration: root.motionEnabled ? Style.duration(root.contentReady ? 160 : 80) : 0; easing.type: Easing.OutCubic } }
```

## Target

Commit an expanded view change in the same handler as the request. Reset `panelScroll.contentY` once for an actual view change or a new opening. Keep the header and tab row at full opacity during category or utility navigation. Reveal only the incoming body from `0.90` to `1` over `Style.duration(160)` with `Easing.OutCubic`. On interruption, use the body’s current opacity as the starting value. Immediate input and reduced motion use `1` directly. Keep the existing opening and closing treatment on the outer scroller with the same scale origin and `160/80` ms timings. Begin its opening fade with the shell morph.

## Repo conventions

Use two-space QML indentation and `Style.duration`. `AgentView.qml:52` shows the existing pointer reveal pattern with a direct view update, a short opacity entrance, and explicit cleanup for hidden or motion-disabled content. `HubSurface.qml:42` owns the existing interruptible size springs.

## Steps

1. Read `README.md`, `DESIGN.md`, `HANDOFF.md` and `AGENTS.md`. Recheck the excerpts in the current worktree. Use `Osd.qml` from the project root as the implementation source.
2. Wrap the existing children after the tab row, starting with the overflow column and ending with Configuration, in one `Column` named `panelBody` with `width: parent.width` and `spacing: panelContent.spacing`. Leave the desktop controls and tabs in `panelContent`. Keep every page in its existing declaration order and preserve the current width, scroll bounds and focus coordinates. Verify that the wrapper contributes zero height and no extra row spacing when all body children are hidden.
3. Remove `contentSwitch` and `contentReady`. In `onExpandedAnyChanged`, retain `pauseTransient()`, `resumeTransient()` and focus-grab cleanup. On opening, assign `contentView = requestedView`, set `panelScroll.contentY = 0`, and settle body opacity at `1`. In `onRequestedViewChanged`, while expanded and when the value differs, assign `contentView = requestedView` and reset scroll immediately. Use `contentView` for the target-width category at `Osd.qml:993` so width and active body follow one committed value. Set a closing guard in `close()` immediately after `panel.prepareCollapse()` and clear it after the close-state assignments. Skip view application while that guard is set so the exit retains the active page. The next opening commits the current request. Retain `contentView` in the IPC state payload.
4. On an eligible in-panel change, stop the body’s `NumberAnimation` and restart it to `1`. Start from `0.90` only if the previous reveal was idle. Set the animation `from` explicitly from the current value on an interruption. When closing or switching to immediate motion, stop it and set `panelBody.opacity = 1`. Keep the selection, interaction and focus updates synchronous. Use the panel-specific motion gate from plan 011 if it is already implemented. Otherwise use `root.motionEnabled`.
5. Bind `panelScroll.opacity` to `root.expandedAny ? 1 : 0` with the existing `160/80` ms motion-gated `NumberAnimation`. Keep the existing `Item.Top` scale and update the outer scroller to its endpoint immediately on motion disable. Verify the compact-to-expanded Music artwork handoff still uses that outer scroller opacity.

## Boundaries

Keep the fixed Wayland allocation, `HubSurface` springs, input masks, hover delays, focus-grab timers and view models. Keep Agents overview/detail motion and hardware polling behavior. Apply project installation and shell restart instructions during implementation.

## Verification

- From the project directory, run `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic QML_DISABLE_DISK_CACHE=1 /usr/lib/qt6/bin/qmltestrunner -input tests/layout` and `node tests/unit/node/test_island_model.mjs`.
- Run `python tests/live_input.py` from the live desktop. In both appearances, record pointer selection sequences among Agents, Music when available, Hardware, History and Settings. Inspect frame by frame. The header remains readable, each destination appears on the selection frame or the next render frame, and rapid reversals leave the last destination visible. Repeat after scrolling the old view, with keyboard and accessible activation, and with each reduced-motion setting enabled independently. Confirm stable surface dimensions via `omarchy-shell island state` and check that focus stays on the selected tab.
- Use current hover and click behavior for the live scenario. The historical `verify_layout.py` includes older interaction assertions.
- Complete when the current source passes the mechanical checks and a live recording confirms every requested transition, including rapid reversals.
