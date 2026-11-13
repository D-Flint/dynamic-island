## 2026-11-13 — Restore compact hover and transparent-area input

`Osd.qml` now expresses each compact pill's input region in window coordinates,
including the compact container's position. Inactive regions have zero size,
pill gaps remain outside the mask, and the expanded region follows its actual
window-relative bounds. This removes dependence on nested `Region.item`
placement. Panel handoff suppression also expires after 400 ms, so it cannot
leave future hover previews disabled.

Installed with `python install.py --restart-shell`; backup:
`backups/20261113-225703/`. The live bar-control regression now uses real pointer
hover instead of opening the island through IPC. All 18 hover + header-click
cases passed on HDMI-A-1, eDP-2 and DP-3 in both appearances, including native
popup output assertions. `tests/live_input.py` also passed actual hover entry,
exit collapse without focus capture, and six clear-area clicks received by a
disposable window below the island on HDMI-A-1. The probe was removed and pointer,
focus, appearance and display preference restored; island left collapsed.
Evidence: `review-assets/island-input-verification.json` and the updated
`bar-controls-display-verification.json`. All 11 shared-surface QML checks and
the island model suite passed. The first offscreen QML attempt hit the GTK
platform theme; rerunning without that theme passed. No media commands were sent.

## 2026-11-13 — Open island bar panels on the clicked display

`Osd.qml` now opens calendar, world-clock and weather through Omarchy's shell
router instead of each widget's global IPC target. The global target selected
the first registered output instance, causing clicks on HDMI-A-1 to open panels
on the laptop. Shell routing selects the live widget on the clicked/focused
output; the calendar uses its installed `d-flint.island-clock` plugin ID.
The native shell's focused-output policy also applies to keyboard activation.

Installed with `python install.py --restart-shell`; final backup:
`backups/20261113-225120/`. QML parsing, display/island model suites and installer
manifest checks passed. `tests/live_bar_controls.py` opens the island through
IPC, then clicks each header control with a virtual pointer and asserts the
actual `omarchy-keyboard-panel` compositor output. All 18 cases passed across
HDMI-A-1, eDP-2 and DP-3 in island and notch styles. Evidence:
`review-assets/bar-controls-display-verification.json`. Display preference,
appearance, pointer and focus were restored; playback preserved and island
collapsed. The earlier control checks verified opening, but missed output
identity; the new regression explicitly checks it.

## 2026-11-13 — Restore covered bar controls inside the island

`Osd.qml` adds calendar, world-clock and weather controls to the expanded header.
They open the existing Omarchy panels and collapse the island immediately,
releasing overlay input and keyboard focus. The header clock also forwards
right-click format cycling and middle-click timezone selection. Compact clock
clicks use the same panel handoff; hover expansion and the compact layout remain.
Accessible action labels are in `i18n/en.json`.

Installed with `python install.py --restart-shell`; final backup:
`backups/20261113-224115/`. QML parsing, island/clock model suites and installer
manifest checks passed. Real virtual-pointer clicks opened all three native
panels in both island and notch appearances, with no island re-expansion while
the native panel was open. Header captures were visually reviewed:
`review-assets/bar-controls-island.png` and `bar-controls-notch.png`.
`review-assets/bar-controls-verification.json` records the six click checks,
focus release, restored appearance and preserved playback. Left the island
collapsed. Right/middle clicks and keyboard activation were not separately
exercised; they use the existing clock IPC, timezone command and button handlers.
