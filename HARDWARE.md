# Hardware tab

Hover the island, then choose **Hardware**. Keyboard RGB, Slash light and fan
curves have separate controls.

**Keyboard RGB:** select the current **Lighting effect** to see the available
effects. In **Static**, drag **Brightness**, focus it and use an arrow key to
adjust by 1%, or enter a whole number from 0 to 100 and press Enter or Tab.
The preset buttons set 20%, 40%, 60%, 80%, and 100%. At 0% the keyboard turns off
and keeps its selected color. Animated effects offer **Off**, **Low**,
**Medium**, and **High**. Switching from Static to an animation uses the
nearest level and restores the full selected color. Choose a color swatch or select
**Edit color** to open the inline picker and exact color controls. Choose a hue
on the spectrum, then adjust saturation and brightness in the color area. Tab
to these controls and use the arrow keys to adjust them. The **HEX** field
shows the current color. Type or paste six hexadecimal digits with an optional
leading `#`, then press Enter or leave the field to apply. Escape cancels a
pending HEX edit. Escape from the color editor returns focus to **Edit color**.
The RGB sliders and number fields also let you enter exact values (0–255).
**Reset color** restores the island's default for that color (red for the first,
black for the second) and preserves the effect, speed, and keyboard brightness.
Breathe lets you pick or reset each color separately. Lighting updates
automatically as you edit. Fast edits are combined into the latest value, and
controls stay active while ASUS applies the change.

Static percentages represent the requested intensity of the selected RGB
color. The bridge rounds each scaled channel to the nearest byte and uses the
ASUS High level for 1–100%. The picker, HEX field, and swatches continue to use
the full color. The bridge saves the original color and percentage in
`$XDG_STATE_HOME/omarchy/island-hardware/keyboard.json` after ASUS verifies the
write. Reopening the panel or restarting the shell recovers the saved values
while the readback matches. If another control changes the keyboard, the panel
uses the current ASUS color and shows the native level as 0%, 33%, 67%, or 100%.

On the GA403UV, **Fn+F2** and **Fn+F3** step Static brightness by 10 percentage
points from the current level. For animated effects, they step through the
native levels. The on-screen display shows the resulting percentage. Reopen
Hardware or select **Reload** to see a change made while the panel was open.

The ASUS HID driver handles the original brightness keycodes before Hyprland
receives them. Install the [keyboard hardware database entry](src/hardware/90-island-ga403uv-keyboard.hwdb)
under `/etc/udev/hwdb.d/`, rebuild it with `systemd-hwdb update`, and
retrigger the built-in keyboard or reboot. With the plugin installed, add
these two local bindings to `~/.config/hypr/bindings.lua` and reload Hyprland:

```lua
-- The ASUS keyboard hwdb sends F19/F24 for the two brightness keys
-- (F23 is avoided because XKB maps it to XF86TouchpadOff).
o.bind("F19", "Keyboard brightness down", 'python3 "$HOME/.config/omarchy/plugins/d-flint.osd/Hardware.py" keyboard-brightness down', { locked = true, repeating = true })
o.bind("F24", "Keyboard brightness up", 'python3 "$HOME/.config/omarchy/plugins/d-flint.osd/Hardware.py" keyboard-brightness up', { locked = true, repeating = true })
```

To return to native shortcuts, remove these two bindings and the installed
hwdb entry, rebuild the database, and reboot to restore the original keycodes.

**Slash light:** open the **Slash light** section to control the LED bar on
the back of the laptop lid. Turn it on to adjust brightness (0–255) or choose
an animation. Brightness applies when you release the slider or press an arrow
key while it has focus. The panel reads the saved values from ASUS on open and
on **Reload**. An unavailable Slash device leaves the other Hardware sections
usable.

**Fan curves:** select the profile to edit (Balanced, Performance or Quiet), then
CPU, GPU or Middle fan. Select any of the eight dots on the graph. Drag it
horizontally to adjust temperature and vertically to adjust fan duty. For an
exact value, enter the temperature in °C or the duty in % below the graph.
Tab and Shift+Tab move between points, including overlapping ones. Left and
Right adjust the selected temperature by 1°C, and Up and Down adjust duty by
one percentage point. Click again on overlapping dots to cycle through them.
The selected point can meet its neighbors but cannot cross them. Turn **Custom
curve enabled** on, then click **Apply curve**. Temperatures are Celsius and duty
is a percentage, not a target RPM. Both temperatures and speeds must be
non-decreasing. Editing a profile does not activate that power profile. Its
curves take effect when ASUS selects it, including AC/battery profile changes.
**Discard edits** reloads the selected curve. **Use BIOS curve for this fan**
disables that selected fan's custom curve; it preserves its stored point values.

**Copy / Paste / Save / Load saved:** the toolbar below the fan selector works
with the selected fan curve, including its custom-enabled setting and any draft
edits. Copy exports readable JSON with exact raw duty values. Select another fan
or profile, then Paste to reuse it there. Apply or discard any existing draft
before switching selections. Paste validates all eight points and loads a draft;
click **Apply curve** to send it to ASUS. Invalid clipboard data leaves the draft
intact.

Save keeps one local preset per fan/profile, replacing that selection's previous
preset. Load saved restores it as a draft, also requiring Apply. Presets survive
shell restarts under `$XDG_STATE_HOME/omarchy/island-hardware/curves/` (normally
`~/.local/state/omarchy/island-hardware/curves/`). Saving a draft does not apply it
or clear the draft indicator. Clipboard and preset operations never write to
ASUS or change the keyboard lighting. Copy the JSON into a file to keep further
versions or share a curve. Only the island's version 1 curve JSON is accepted.

The fan graph and number fields share the same draft, applied only on **Apply
curve**. Live keyboard updates preserve that fan draft, and applying a fan curve
preserves keyboard lighting. If a keyboard write fails, the error is shown and
**Apply keyboard lighting** appears to retry the current values.
Reload and closing/reopening the panel load the current ASUS
settings. Apply or discard fan drafts before changing fan/profile. Short displays
can scroll; keyboard focus brings fields and actions into view.

The readings show CPU package temperature and the selected fan's actual RPM.
Temperature and RPM refresh every three seconds only while Hardware is visible.
The firmware manages fan response independently of island visibility or shell
lifetime. No root daemon, raw embedded-controller writes, or GPU-waking
temperature polling is added.

`Hardware.py` uses `busctl` to talk to the installed `asusd` 6.5.0 service.
Keyboard writes target the built-in GA403UV USB product 19b6; the other Aura
device is never included. Slash light writes target one property on the separate
193b device's `xyz.ljones.Slash` interface. Fan writes target one profile/fan. Requests are
validated before daemon access, and successful writes are read back. Before
each write, settings are saved under
`$XDG_STATE_HOME/omarchy/island-hardware/before-*.json` (normally
`~/.local/state/omarchy/island-hardware/`). Missing hardware, invalid curves and
daemon failures are displayed in the panel. This bridge deliberately targets
this laptop, rather than guessing device IDs on other ASUS models.

ROG Control Center 6.5.0 was also installed through the package manager as a
standalone alternative. The island uses ASUS D-Bus directly and does not launch
or depend on that application's window.

Verification:

```bash
python tools/check.py python test_hardware test_install_manifest
python tools/check.py qml hardware
node tests/unit/node/test_island_model.mjs
python tests/live_hardware.py --keyboard-color
python tests/live_hardware.py --keyboard-brightness
python tests/live_hardware.py --slash
python tests/live_hardware.py
python tests/live_hardware_transfer.py
```

The picker check verifies graphical color selection, reset, and isolation from
other hardware settings through real Wayland input and ASUS readback. The Qt
suite also covers keyboard use, Breathe's second color, and edits during writes.

The brightness check drags the slider with real Wayland input, verifies 37%
through ASUS readback, and checks restart, external changes, and isolation from
the fan draft and Slash light. It restores the original settings. A physical
view of the keys is required to confirm the visible dimming separately.

The Slash check verifies power, brightness and animation through Wayland input
and ASUS readback, captures Island and Notch, and restores the original settings.

The broader live check drags an RGB slider, checks ASUS readback during continuous movement
and before release, checks the final value and automatic number-field/brightness
updates, then edits an inactive, disabled fan
curve, exercises custom enable/BIOS restore and all three fan selectors, then
restores the original hardware settings. It uses real Wayland pointer/keyboard
input, supports displays with nonzero layout origins, and leaves the island
collapsed. Evidence is in `review-assets/hardware-verification.json` and the
`hardware-*-live.png` captures. It verifies ASUS persistence and UI wiring; it
does not heat the laptop to each curve point or measure a fan's thermal response.

This is an Operate surface extending the existing island: one glass shell,
flat sections, grayscale controls, existing focus treatment and reduced-motion
behavior. Its section tabs separate live lighting controls from fan curves with explicit Apply.
No visual identity or design-token change is introduced.
