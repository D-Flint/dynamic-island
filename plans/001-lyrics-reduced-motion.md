# 001 — Respect island reduced motion in lyrics

| Status | Baseline | Severity | Category | Scope |
| --- | --- | --- | --- | --- |
| Implemented | `d147eb4` plus working-tree changes, 18 November 2026 | Medium | Accessibility | `MusicView.qml` and `tests/music/tst_music.qml` |

## Problem

The expanded lyric ListView takes its scroll duration directly from the shell style at `MusicView.qml:85`. The island preference also lives on `hub.motionEnabled`. Compact lyrics already honor that property at `Osd.qml:918`.

```qml
      highlightRangeMode: ListView.StrictlyEnforceRange
      preferredHighlightBegin: 24; preferredHighlightEnd: 24
      highlightMoveDuration: Style.duration(180)
      highlightMoveVelocity: -1
```

## Target

Use `view.hub.motionEnabled ? Style.duration(180) : 0` for `highlightMoveDuration`. Keep the active timed line in its existing centered row. Setting reduced motion during a highlight move settles on that line, and later highlight changes land immediately. Keep the original 180 ms scroll in ordinary motion and the existing 24 px row and highlight offsets.

## Repo conventions

Use two-space QML indentation, camelCase and `Style.duration`. Match the gate passed to `CompactMediaTitle.qml:14` from `Osd.qml:918`. Use the existing ListView and fixture.

## Steps

1. Read `README.md`, `DESIGN.md`, `HANDOFF.md` and `AGENTS.md`. Locate `timedLyrics` in `MusicView.qml` and apply the target duration binding.
2. Check the active-line position during a live reduced-motion change. If the duration update leaves an old highlight move active, settle with `lyrics.positionViewAtIndex(lyrics.currentIndex, ListView.SnapPosition)` when the gate turns off, guarded by `lyrics.visible` and a valid index. Check the first and last lines in the bounded viewport, including the existing backward-seek path.
3. Give the test hub in `tests/music/tst_music.qml` a mutable `motionEnabled` defaulting to `true` and restore it in `init()`. Extend `test_timed_lyric_scroll()` to assert an island-only toggle yields duration `0` and the expected active-row position after a frame. Keep its distinct global `Style.reducedMotion` assertion. Test re-enabling motion and forward/backward seeks.

## Boundaries

Keep synced lyric timing, typography, media transport, viewport dimensions and compact lyric behavior. Apply project installation and shell restart instructions during implementation.

## Verification

- From the project directory, run `QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic QML_DISABLE_DISK_CACHE=1 /usr/lib/qt6/bin/qmltestrunner -input tests/music -import tests/music/imports MusicView::test_timed_lyric_scroll`. The selected case should pass with no generated screenshot. Use a disposable copy if running the entire Music suite, which regenerates fixtures.
- With synced lyrics available, advance a line and seek backward in ordinary motion. Repeat with island reduced motion and global reduced motion independently. Toggle each setting while a line is moving. The text selection and viewport settle on the correct line, and ordinary playback retains the existing brief scroll.
