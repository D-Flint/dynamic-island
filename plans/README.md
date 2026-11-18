# Dynamic Island animation plans

The 18 November 2026 audit used the working tree at `d147eb4`, including local QML edits. The selected core pass covers keyboard input, panel transitions, drag release, lyrics and OSD progress. Earlier plans use their own recorded baselines.

| # | Plan | Severity | Status |
| --- | --- | --- | --- |
| 001 | [Respect island reduced motion in lyrics](001-lyrics-reduced-motion.md) | MEDIUM | Implemented |
| 002 | [Respect island reduced motion in OSD progress](002-progress-reduced-motion.md) | MEDIUM | Implemented |
| 003 | [Make keyboard pill reordering immediate](003-keyboard-reordering.md) | MEDIUM | Superseded by 011 |
| 004 | [Soften button press feedback](004-subtle-press-feedback.md) | MEDIUM | TODO |
| 005 | [Preserve disappearing pills through their exit fade](005-pill-exit-lifecycle.md) | LOW | TODO |
| 006 | [Fade pointer-driven agent view changes](006-agent-view-reveal.md) | LOW | Present in source and covered by Qt tests |
| 007 | [Fade in newly loaded local artwork](007-artwork-readiness-fade.md) | LOW | TODO |
| 008 | [Stabilize collapse handoff](008-collapse-handoff.md) | HIGH | IMPLEMENTED; hover acceptance pending |
| 009 | [Switch the panel body immediately](009-immediate-tab-transitions.md) | HIGH | Implemented |
| 010 | [Settle reordered pills from the release position](010-continuous-pill-drag.md) | HIGH | Implemented |
| 011 | [Make keyboard navigation immediate](011-scope-keyboard-motion.md) | HIGH | Implemented |

The core pass landed in order 011 → 009 → 010 → 001 → 002. Plan 011 introduced the motion gates used by 009 and 010. Plans 004, 005 and 007 remain available for later work.

Use `improve-animations execute <absolute plan path>` for implementation and motion review. Follow the project’s installation, verification and change-record instructions during execution.

The implementation passed 58 Qt layout, Agents and Music checks, three Node suites and the installer manifest check. The live desktop passed real pointer view switches, immediate tab arrows and Escape, fixed surface size, drag release, synthetic OSD progress and expiry, hover and click-through, and the six native header handoffs on eDP-2. Captures in both appearances showed the held position on the first release image and the pill back in its single visible slot on settlement. The lyrics toggle was tested in Qt, and live progress used the island reduced-motion preference. Multi-pill placement, accessible activation through an external screen reader and system-wide motion settings were outside the live checks. See `../CHANGELOG.md` for installation details.

Plan 008 records the earlier installation, live IPC collapse and fixed surface checks. Later hover and click-through checks are recorded in `HANDOFF.md` under “Hover and click-through recovery.” Frame-by-frame acceptance for the collapse flicker remains part of the live check.
