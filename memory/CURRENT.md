# Current handoff

Updated 2026-11-19.

- Edit feature source under [src/](../src/) using the [element map](../FILE_TREE.md). The [manifest](../tools/layout.py) stages the flat plugin expected by Omarchy and by the Qt Quick tests.
- Hardware → Keyboard RGB has installed one-click presets, an inline color picker, and per-color reset. Run `python tools/check.py qml hardware` for its tests. [Desktop results](../review-assets/hardware-color-verification.json) confirm the primary preset, picker and reset on eDP-2.
- The latest committed desktop handoff reports wrapped expanded Music lyrics installed and checked on HDMI-A-1. Its evidence and earlier desktop updates are in [HANDOFF.md](HANDOFF.md). The source reorganization was verified offline.
- The broader test audit remains open. Use the feature matrix in [TEST_AUDIT.md](../TEST_AUDIT.md) to identify missing live, hardware, or accessibility checks before resuming the audit.
- Run `python tools/check.py qml music` for lyric wrapping and `python tools/check.py python`, `python tools/check.py node`, or `python tools/check.py qml` for the complete offline suites. Run commands from `dynamic-island/`.
