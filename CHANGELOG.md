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
