# Current handoff

Updated 2026-11-25.

- Revision 41 shows up to three looping EasyEffects presets under **Audio**, with gradients at both edges. Wheel or drag to center and automatically apply a preset. Tab through the options and press Enter or Space to apply from the keyboard. The [changelog](CHANGELOG.md) records desktop verification and installer backups.
- Edit feature source under [src/](../src/) using the [element map](../FILE_TREE.md). The [manifest](../tools/layout.py) stages the flat plugin expected by Omarchy and by the Qt Quick tests.
- The installed Notifications tab starts with app groups collapsed. Select an app header to show its messages. Open groups stay open across filters and tab visits until closed or the shell restarts. Unread and attention counts remain visible on collapsed headers. See the [Qt history tests](../tests/notifications/tst_notification_view.qml) and [deployment record](CHANGELOG.md).
- Hardware → Keyboard RGB shows effect, brightness, and presets on the [installed overview](../review-assets/hardware-keyboard-overview-live.png). **Edit color** opens the [picker, HEX, RGB, and reset](../review-assets/hardware-keyboard-editor-live.png). Run `python tools/check.py qml hardware` for the focus and disclosure checks. The [live color check](../tests/live_hardware.py) verified ASUS readback on eDP-2 and restored the original settings.
- Island buttons stay transparent. Secondary controls sit flat at rest, while selection, primary actions, hover, and focus use outlines. Both Hardware tabs keep their outlines. See the [installed Hardware view](../review-assets/island-selective-outlines-live.png).
- Music has installed 10-second rewind and forward controls beside play/pause. Run `python tests/mpris_runtime/run.py` to exercise them on a private player. See the [changelog](CHANGELOG.md) for desktop verification and the installation backup.
- The expanded Music preview shows the active lyric first, followed by up to two upcoming lines. Active lyrics wrap to fit. The order was verified on eDP-2 after installation. See the [changelog](CHANGELOG.md) for checks and the installation backup.
- The broader test audit remains open. Use the feature matrix in [TEST_AUDIT.md](../TEST_AUDIT.md) to identify missing live, hardware, or accessibility checks before resuming the audit.
- Run `python tools/check.py qml music` for lyric layout and `python tools/check.py python`, `python tools/check.py node`, or `python tools/check.py qml` for the complete offline suites. Run commands from `dynamic-island/`.
