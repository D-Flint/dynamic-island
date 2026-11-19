# 010 — Settle reordered pills from the release position

| Status | Baseline | Severity | Category | Scope |
| --- | --- | --- | --- | --- |
| Implemented | `d147eb4` plus working-tree changes, 18 November 2026 | High | Interruptibility and physicality | `Osd.qml` and live pointer checks |

## Problem

`Osd.qml:1298` adds drag displacement after the spring-driven `x` through a transform. The release and cancellation handlers clear that displacement immediately at `Osd.qml:1322`, leaving the animation to continue from the model position. `PillRegion` describes the window-relative `pill.x` rectangle at `Osd.qml:1250`, so its rectangle also omits the displayed displacement.

```qml
    transform: Translate { x: pill.dragOffset }
```

```qml
      onReleased: { if (Math.abs(distance) > 40) root.moveCategory(pill.kind, distance > 0 ? 1 : -1); pill.dragOffset = 0 }
      onCanceled: pill.dragOffset = 0
```

## Target

Use the pill’s displayed `x` during dragging and settling. Keep the current `40` px reorder threshold, `100` px maximum travel in each direction and one-slot reorder. A release, cancelled drag, or release before the threshold starts a spring at the last visible position and targets the current model position. The existing position spring uses `spring: 4.5`, `damping: 0.32`, `epsilon: 0.25`. With reduced motion, movement follows the pointer directly and the release lands immediately. A new drag can interrupt settlement at the displayed position.

## Repo conventions

Use two-space QML indentation and camelCase. `HubSurface.qml:23` snapshots displayed geometry before a state change. `Osd.qml:1245` uses explicit window coordinates so pill input regions track their presentation.

## Steps

1. Read `README.md`, `DESIGN.md`, `HANDOFF.md` and `AGENTS.md`. Recheck `CompactPill`, `PillRegion`, `moveCategory`, `captureOrigin` and both hover timers in `Osd.qml`.
2. Replace the drag-only transform and the `Behavior on x` in `CompactPill` with `readonly property real targetX: root.clusterModel.positions[kind] || 0`, `x: presentedX`, and an explicit `SpringAnimation` targeting `presentedX`. Keep the existing `Behavior on width`. Initialize `presentedX` to `targetX` on completion. When idle and `targetX` changes, stop the position spring, then start it from `presentedX` toward `targetX`. Set `presentedX = targetX` directly when the compact motion gate is off or the pill does not participate. Disable autonomous position updates during a drag. If the gate turns off mid-settle, stop the spring and apply the endpoint. Use plan 011’s compact motion gate when available.
3. At a reorderable pill’s press, record its current `presentedX` and the pointer’s cluster-local `x` using the existing `mapToItem(cluster, ...)`. Stop any running position spring. On movement set `presentedX` to the captured pill position plus the clamped pointer displacement. Retain the unbounded `distance` for the `40` px decision. Use a root drag flag for the duration of the reorderable press to suppress hover entry and stop the pending hover-entry timer. Clear that flag on release, cancellation and removal of the dragged pill. During drag the existing `PillRegion` coordinates now follow the moving `pill.x`.
4. On release above the threshold, invoke `moveCategory` while the drag still owns `presentedX` so model reevaluation cannot start a conflicting position animation. Release that ownership and settle to `targetX`. Apply the same settle without reordering when the movement is below the threshold or the grab is cancelled. Retain normal click activation below the threshold and suppress it for a completed reorder. Settle immediately if `participating` is lost. Keep the existing placement spring on the cluster, explicit pill masks, and hover occupancy checks.

## Boundaries

Keep the persisted category-order format, accepted drag range, model reorder rules, shell bounds and compact spacing. Keep keyboard reordering under plan 011. Apply project installation and shell restart instructions during implementation.

## Verification

- Run `node tests/unit/node/test_island_model.mjs` and `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic QML_DISABLE_DISK_CACHE=1 /usr/lib/qt6/bin/qmltestrunner -input tests/layout` from the project directory.
- With at least two reorderable activities visibly present, use the virtual-pointer helper from `tests/live_input.py` or physical input. Record left and right reorders, below-threshold release, cancellation, and a re-grab before the spring settles. Inspect the first frame after release. The pill begins from the held position, reaches the correct slot, and remains under the pointer during the next drag. Check with island and notch appearances, both reduced-motion settings separately, and a dwell longer than `180` ms during the drag. Tap an input gap with `python tests/live_input.py` after settling and confirm it still passes through. Verify the saved category order and restore the original preferences.
- Complete when recordings show continuous release and re-grab, and the saved order and click-through checks pass.
