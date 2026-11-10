# Dynamic Island animation plans

Source baseline: `583b3b0`, 10 November 2026. Plans only; no source changes or runtime verification performed during planning. Active installed sources were audited; backups, before-* files and review snapshots are historical evidence.

| # | Plan | Severity | Status |
| --- | --- | --- | --- |
| 001 | [Respect island reduced motion in lyrics](001-lyrics-reduced-motion.md) | MEDIUM | TODO |
| 002 | [Respect island reduced motion in progress](002-progress-reduced-motion.md) | MEDIUM | TODO |
| 003 | [Make keyboard pill reordering immediate](003-keyboard-reordering.md) | MEDIUM | TODO |
| 004 | [Soften button press feedback](004-subtle-press-feedback.md) | MEDIUM | TODO |
| 005 | [Preserve disappearing pills through their exit fade](005-pill-exit-lifecycle.md) | LOW | TODO |
| 006 | [Fade pointer-driven agent view changes](006-agent-view-reveal.md) | LOW | TODO |
| 007 | [Fade in newly loaded local artwork](007-artwork-readiness-fade.md) | LOW | TODO |
| 008 | [Stabilize collapse handoff](008-collapse-handoff.md) | HIGH | IMPLEMENTED; hover acceptance pending |

Execute 008 → 001 → 002 → 003 → 004 → 005 → 006 → 007. Plan 008 addresses the user-reported collapse flicker and takes priority; verify its handoff again after 005. Plans 001–005 correct existing behavior; 006–007 are selected optional additions. No hard code dependencies, but preserve prior changes when touching shared files. Run shared suites once after the combined changes unless an intermediate failure needs diagnosis. Do not replace the intentional spring-based surface morph with fixed-duration web motion prescriptions.

Use `improve-animations execute <absolute plan path>` to dispatch implementation and review through the skill's executor workflow. Execution must follow applicable local instructions and review the final diff with the review-animations skill. A plan is not implementation evidence.

Audit limits: no live motion capture or performance trace was taken. External shell Toast internals are outside this repository. Notifications.qml's current-state snapshots, shared easing, 250/200ms arrival/departure timing and immediate keyboard dismissals are deliberate and have no confirmed defect from this audit.

Plan 008 implementation: 11 Qt layout tests pass; two QML files installed with backup. Live IPC collapse and fixed surface size checked; see plan 008 for recording evidence and pending hover acceptance. Other plans remain TODO.
