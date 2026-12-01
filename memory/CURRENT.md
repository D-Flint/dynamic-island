# Current handoff

Updated 2026-12-01.

- Prepared the repository for GitHub publication on stock Omarchy + Hyprland desktops: [install.py](../install.py) bootstraps missing `d-flint.osd` and `d-flint.notifications` clones from `omarchy-plugin-catalog`, activates them in `shell.json`, seeds missing `shell.json` from Omarchy defaults, guards backups, and cleans up newly created plugin directories on rollback; [.gitignore](../.gitignore) ignores `backups/`, `__pycache__/`, and local artifacts; [README.md](../README.md#installation-omarchy) documents prerequisites, optional dependencies, install, and uninstall/restore; and [test_install.py](../tests/unit/python/test_install.py) covers fresh-install, existing-install, and rollback paths. Installed cleanly on this desktop with `python install.py --restart-shell` (backup `backups/20261201-114558/`).

- Revision 44 adds side chevrons to the looping EasyEffects preset row when multiple presets are available. Wheel input over both hints was verified on eDP-2 and the original preset was restored. See the [desktop capture](../review-assets/audio-preset-scroll-hints.png).

- Installed the architecture pass for notification history, Agents capacity, Codex discovery, Hardware reads, and hub transitions. The [changelog](CHANGELOG.md) includes the desktop checks and install backup.

- Fn+F2/F3 use 10-point steps for Static keyboard RGB on the GA403UV. The udev remap and Hyprland bindings are installed, and both physical keys were confirmed on the laptop. Animated effects use native levels. See the [hardware guide](../HARDWARE.md).

- Hardware → Keyboard RGB now has an installed Static percentage slider with exact entry and five presets. ASUS read back RGB [94, 0, 0] at 37% for the selected [255, 0, 0]. The original settings were restored after checking restart, external changes, and fan and Slash isolation. Physical observation of dimming remains pending. See the [guide](../HARDWARE.md) and [desktop evidence](../review-assets/hardware-keyboard-brightness-verification.json).

- Installed the hover-dismissal fix. Header navigation keeps the hub tied to the pointer, and a hover preview closes when follow-focus moves it to a different output. Display confirmation now preserves hover-preview ownership so unhovering still closes the expanded island after keeping or reverting display edits. The [live pointer test](../tests/live_input.py) passed in both appearances, and live refresh-rate confirmation/unhover passed on eDP-2.

- Revision 43 adds refresh-rate selection at the current display resolution. On eDP-2, 60 Hz previewed and persisted across a shell restart, and the original 120 Hz mode was restored. [Desktop capture](../review-assets/display-refresh-live.png).

- Revision 42 adds **Displays** beside Audio and Hardware. Confirmed layouts survive shell and compositor restarts. The [verification record](../review-assets/displays-verification.json) covers all three physical displays and temporary-output recovery. The desktop is back on its original layout. See the [display guide](../README.md#display-arrangement) for controls and hook removal.

- Hermes Agent sessions are discovered automatically and use the upstream white mark. The installed [Agents panel](../review-assets/hermes-provider-live.png) showed the mark beside the already-open CLI session. Gateway work is shown in aggregate. See the [changelog](CHANGELOG.md) and [Hermes lifecycle checks](../tests/unit/python/test_hermes_status.py).
- Revision 41 shows up to three looping EasyEffects presets under **Audio**, with gradients at both edges. Wheel or drag to center and automatically apply a preset. Tab through the options and press Enter or Space to apply from the keyboard. The [changelog](CHANGELOG.md) records desktop verification and installer backups.
- Edit feature source under [src/](../src/) using the [element map](../FILE_TREE.md). The [manifest](../tools/layout.py) stages the flat plugin expected by Omarchy and by the Qt Quick tests.
- The installed Notifications tab starts with app groups collapsed. Select an app header to show its messages. Open groups stay open across filters and tab visits until closed or the shell restarts. Unread and attention counts remain visible on collapsed headers. See the [Qt history tests](../tests/notifications/tst_notification_view.qml) and [deployment record](CHANGELOG.md).
- Hardware → Keyboard RGB shows effect, brightness, and presets on the [installed overview](../review-assets/hardware-keyboard-overview-live.png). **Edit color** opens the [picker, HEX, RGB, and reset](../review-assets/hardware-keyboard-editor-live.png). Run `python tools/check.py qml hardware` for the focus and disclosure checks. The [live color check](../tests/live_hardware.py) verified ASUS readback on eDP-2 and restored the original settings.
- Hardware → Slash light controls the GA403UV's lid LED bar. The [live check](../review-assets/hardware-slash-verification.json) verified power, brightness and animation via ASUS readback and restored the original values.
- Island buttons stay transparent. Secondary controls sit flat at rest, while selection, primary actions, hover, and focus use outlines. Hardware section tabs keep their outlines. See the [installed Hardware view](../review-assets/hardware-slash-live.png).
- Music has installed 10-second rewind and forward controls beside play/pause. Run `python tests/mpris_runtime/run.py` to exercise them on a private player. See the [changelog](CHANGELOG.md) for desktop verification and the installation backup.
- The expanded Music preview shows the active lyric at 16 px, followed by upcoming lines at 14 px and 12 px. Active lyrics wrap to fit. See the [changelog](CHANGELOG.md) for checks and installation details.
- The broader test audit remains open. Use the feature matrix in [TEST_AUDIT.md](../TEST_AUDIT.md) to identify missing live, hardware, or accessibility checks before resuming the audit.
- Run `python tools/check.py qml music` for lyric layout and `python tools/check.py python`, `python tools/check.py node`, or `python tools/check.py qml` for the complete offline suites. Run commands from `dynamic-island/`.
