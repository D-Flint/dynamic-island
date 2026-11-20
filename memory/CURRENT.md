# Current handoff

Updated 2026-11-20.

- Edit feature source under [src/](../src/) using the [element map](../FILE_TREE.md). The [manifest](../tools/layout.py) stages the flat plugin expected by Omarchy and by the Qt Quick tests.
- Notifications shows compact history rows. Select a row for its message and actions. The Unread filter shows the count, and active urgent alerts can open expanded. See the [sample overview](../review-assets/notifications-overview-SYNTHETIC-live.png), [expanded row](../review-assets/notifications-expanded-SYNTHETIC-live.png), and [Qt history tests](../tests/notifications/tst_notification_view.qml).
- Hardware → Keyboard RGB shows effect, brightness, and presets on the [installed overview](../review-assets/hardware-keyboard-overview-live.png). **Edit color** opens the [picker, HEX, RGB, and reset](../review-assets/hardware-keyboard-editor-live.png). Run `python tools/check.py qml hardware` for the focus and disclosure checks. The [live color check](../tests/live_hardware.py) verified ASUS readback on eDP-2 and restored the original settings.
- Island buttons and tabs use transparent interiors with thin outlines. Selection, primary actions, hover, and focus use brighter outlines. See the installed [Hardware](../review-assets/island-outline-buttons-hardware.png) and [Timer](../review-assets/island-outline-buttons-timer.png) views.
- Music has installed 10-second rewind and forward controls beside play/pause. Run `python tests/mpris_runtime/run.py` to exercise them on a private player. See the [changelog](CHANGELOG.md) for desktop verification and the installation backup.
- The expanded Music preview shows the active lyric first, followed by up to two upcoming lines. Active lyrics wrap to fit. The order was verified on eDP-2 after installation. See the [changelog](CHANGELOG.md) for checks and the installation backup.
- The broader test audit remains open. Use the feature matrix in [TEST_AUDIT.md](../TEST_AUDIT.md) to identify missing live, hardware, or accessibility checks before resuming the audit.
- Run `python tools/check.py qml music` for lyric layout and `python tools/check.py python`, `python tools/check.py node`, or `python tools/check.py qml` for the complete offline suites. Run commands from `dynamic-island/`.
