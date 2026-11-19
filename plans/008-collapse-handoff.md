# 008 — Stabilize the expanded-to-compact handoff

- **Status**: IMPLEMENTED — live hover acceptance pending
- **Commit**: 583b3b0
- **Severity**: HIGH
- **Category**: Interruptibility / cohesion
- **Estimated scope**: Osd.qml, HubSurface.qml, tests/layout/tst_surface.qml

## Problem

User reports compact-pill flicker when the expanded surface collapses. Code confirms competing render paths and immediate geometry retargeting; a live frame capture is required to distinguish their contributions.

Current `/home/d-flint/Work/dynamic-island/Osd.qml:755`:

```qml
visible: root.islandEnabled && (!root.expandedAny || panel.morph < 0.999)
enabled: !root.expandedAny
opacity: 1 - panel.amount
```

The panel is declared later and remains opaque while compact pills fade beneath it. `/home/d-flint/Work/dynamic-island/HubSurface.qml:30`:

```qml
visible: expanded || morph > 0.001
```

Raw spring morph controls visibility, while clamped amount controls geometry and cluster opacity. Overshoot around zero can toggle shell visibility; this is a hypothesis to measure, not a verified runtime trace.

`Osd.qml:890` derives expandedX directly from root.hoverPreview. Both close() and hover exit clear hoverPreview at the start of collapse. Thus the expanded endpoint can change while morph is still near 1. Compact endpoints also switch from captured to live values as expandedAny becomes false.

## Target

A collapse must start at the exact last rendered rectangle, retain its expanded endpoint throughout the exit, and finish with one compact background. No one-frame background/rim removal, horizontal teleport, or spring rebound that reintroduces the shell after handoff.

Keep spring 4.5 / damping 0.32 (hover expansion spring 2.5), epsilon values, fixed Wayland window allocation and hover delays. Do not add arbitrary timers or replace the spring with fixed-duration animation.

## Repo conventions to follow

Qt Quick, two-space indentation, camelCase properties. HubSurface already exposes clamped amount. Existing layout tests exercise rapid reversal and immediate reduced motion. Treat browser CSS layout-performance rules as inapplicable without Qt profiling evidence.

## Steps

1. Read README.md, DESIGN.md and applicable AGENTS.md. Read Osd.qml close(), hoverExit, captureOrigin(), cluster and panel bindings plus HubSurface.qml before edits. Confirm current source against the excerpts.
2. Capture a normal hover expansion/collapse with music and agents present. Inspect frame-by-frame shell position, width, opacity, cluster opacity and morph, including negative overshoot. Record whether the flicker comes from overlap, endpoint changes or hover reopening. Do not claim any hypothesis confirmed without evidence.
3. Separate live desired expanded geometry from the geometry retained during closing. Cache the rendered expanded endpoint before clearing hoverPreview/expanded flags; retain it until collapse settles. Ensure no binding reevaluation during close changes the expanded endpoint. For category changes while open, preserve existing interruptible size behaviors. On reversal, resume from current rendered geometry, not the cached opening rectangle. Use properties/state, not a new Timer.
4. Give the shared shell an explicit render handoff tied to the same clamped progress used by compact opacity. Starting implementation: shell opacity equals amount, compact opacity equals 1-amount; keep shell geometry interpolation. Verify actual graphite alpha visually; if two shells remain perceptibly double-painted, render only one background for the origin pill during overlap, keeping its content crossfade separate. Do not draw two opaque backgrounds at the compact endpoint. No new independent duration or easing; use the existing morph clock.
5. Use the same presentation progress for shell visibility, geometry and handoff. At settled collapse hide the shell and keep it hidden through residual spring overshoot until a new expansion. Do not clamp/reset raw spring state every frame: retain continuity and velocity for a reversal. If raw overshoot causes visible rebound, gate the completed closing presentation rather than altering the deliberate spring personality globally.
6. Keep input ownership distinct from visual opacity: a fading shell must not steal input after collapse completes; compact pills must be usable at completion. Preserve existing hover occupancy guards. Ensure making a surface invisible cannot schedule a fresh hover expansion while the pointer is outside. Do not change hover delays to conceal flicker.
7. Add regressions to tests/layout/tst_surface.qml: collapse after full expansion; collapse before expansion finishes; reopen mid-collapse; reduced motion; and endpoint stability when hover mode clears. For integration-only cluster behavior, extend the existing live layout verifier only as needed and preserve its cleanup. Record live evidence before marking complete.
8. Update this plan and plans/README.md with implementation status and verification evidence. Prioritize this fix ahead of additive motion work.

## Boundaries

- Source changes are for the executor, not the audit/planning stage.
- Do not alter compositor surface geometry, palette, content sizing, pinning, notification security, lifecycle models or pointer hover delays.
- No new dependencies or unconditional animation loops.
- Coordinate with plan 005: compact departure fade and collapse handoff are separate lifecycles. Preserve departure input-mask exclusions.
- If source differs materially from the baseline, report drift before modifying it.

## Verification

- **Mechanical**: from /home/d-flint/Work/dynamic-island run `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic /usr/lib/qt6/bin/qmltestrunner -input tests/layout` and `node tests/unit/node/test_island_model.mjs`. Expect all passing; report unavailable Qt imports rather than calling them passes.
- **Feel check**: record full and interrupted hover collapse with one and multiple pills, left/center/right placement and notch mode. Inspect frame-by-frame: no lateral jump on exit, no dark rim popping off at completion, no compact background blinking, and no reappearance after settling. Reverse direction rapidly at least ten times. Repeat with island reduced motion and global reduced motion independently; both must land immediately and remain usable. Keep fixed Wayland surface dimensions throughout.
- **Done when**: regression coverage passes and the user's reported compact flicker cannot be reproduced in live capture. Source-only reasoning is insufficient to mark this DONE.

## Execution evidence — 10 November 2026

Implemented in HubSurface.qml, Osd.qml and tests/layout/tst_surface.qml; installed only HubSurface.qml and Osd.qml with backup at backups/collapse-fix-20261110-123126/. Geometry snapshots preserve closing endpoints; interrupted opening retains rendered geometry; shell opacity shares clamped presentation progress; completed collapse ignores spring rebound; reduced motion bypasses in-flight presentation.

Validation: 11 Qt layout checks passed with no warnings. git diff --check passed. test_island_model.mjs fails at line 27 (expected action, actual important), independently reproduced on unchanged baseline. No model code changed.

Live IPC expansion/collapse completed with surfaceWidth 1440 and surfaceHeight 620 unchanged. Captured three cycles without audio at review-assets/collapse-after/collapse.mp4 and inspected a filmstrip. Sparse IPC screenshots alone cannot prove absence of a single-frame artifact; hover pointer probe did not trigger expansion in this clock-only setup. Full real-hover acceptance across multi-pill placements remains pending; do not mark DONE yet.

### Motion review

| Before | After | Why |
| --- | --- | --- |
| Opaque shell removed over emerging compact pills | Shell opacity follows clamped morph progress | Removes abrupt opaque background handoff |
| Hover flags retarget closing endpoints | close() snapshots rendered geometry first | Keeps collapse start stable |
| Raw spring progress controls visibility | Completed collapse latches presentation at zero | Prevents residual spring reappearance |
| Disabled motion leaves running spring visible | Presentation selects settled state immediately | Honors reduced motion mid-collapse |

Verdict: Approve source change. Existing Qt scene-graph sizing springs are intentional; browser CSS layout restrictions do not directly apply. Full user-visible hover acceptance remains pending as described above.
