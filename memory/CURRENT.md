# Current handoff

Updated 2026-11-19.

- Edit feature source under [src/](../src/) using the [element map](../FILE_TREE.md). The [manifest](../tools/layout.py) stages the flat plugin expected by Omarchy and by the Qt Quick tests.
- Hardware → Keyboard RGB has an installed HEX input and display alongside the presets, picker, and reset. Run `python tools/check.py qml hardware` for its tests. [Desktop results](../review-assets/hardware-color-verification.json) confirm HEX entry, picking and reset on eDP-2.
- Music has installed 10-second rewind and forward controls beside play/pause. Run `python tests/mpris_runtime/run.py` to exercise them on a private player. See the [changelog](CHANGELOG.md) for desktop verification and the installation backup.
- The expanded Music preview shows the active lyric first, followed by up to two upcoming lines. Active lyrics wrap to fit. The order was verified on eDP-2 after installation. See the [changelog](CHANGELOG.md) for checks and the installation backup.
- The broader test audit remains open. Use the feature matrix in [TEST_AUDIT.md](../TEST_AUDIT.md) to identify missing live, hardware, or accessibility checks before resuming the audit.
- Run `python tools/check.py qml music` for lyric layout and `python tools/check.py python`, `python tools/check.py node`, or `python tools/check.py qml` for the complete offline suites. Run commands from `dynamic-island/`.
