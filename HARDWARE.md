# Hardware tab

Hover the island, then choose **Hardware**. Keyboard RGB and fan curves are
independent; no temperature-to-color automation is installed.

**Keyboard RGB:** choose an effect, adjust the three RGB channels (0–255) with
sliders or number fields, choose brightness and click **Apply keyboard lighting**.
Breathe has a second color; animated effects have a speed selector. Controls
retain the island's grayscale design; color is applied to the physical keyboard.

**Fan curves:** select the profile to edit (Balanced, Performance or Quiet), then
CPU, GPU or Middle fan. Edit the eight temperature/duty points, turn **Custom
curve enabled** on, then click **Apply curve**. Temperatures are Celsius and duty
is a percentage, not a target RPM. Both temperatures and speeds must be
non-decreasing. Editing a profile does not activate that power profile. Its
curves take effect when ASUS selects it, including AC/battery profile changes.
**Discard edits** reloads the selected curve. **Use BIOS curve for this fan**
disables that selected fan's custom curve; it preserves its stored point values.

The graph and number fields share the same draft. RGB and fan edits take effect
only on Apply. Applying either feature preserves the other feature’s unsaved draft.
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
device is never included. Fan writes target one profile/fan. Requests are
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
python -m unittest -v test_hardware.py test_install_manifest.py
node test_island_model.mjs
python tests/live_hardware.py
```

The live check briefly changes one RGB channel and an inactive, disabled fan
curve, exercises custom enable/BIOS restore and all three fan selectors, then
restores the original hardware settings. It uses real Wayland pointer/keyboard
input, supports displays with nonzero layout origins, and leaves the island
collapsed. Evidence is in `review-assets/hardware-verification.json` and the
`hardware-*-live.png` captures. It verifies ASUS persistence and UI wiring; it
does not heat the laptop to each curve point or measure a fan's thermal response.

This is an Operate surface extending the existing island: one glass shell,
flat sections, grayscale controls, existing focus treatment and reduced-motion
behavior. Its first view prioritizes separate RGB/fan tasks and explicit Apply.
No visual identity or design-token change is introduced.
