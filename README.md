# Dynamic Island for Omarchy

**A quiet, live surface for your Omarchy desktop.** See your clock, coding activity, music, notifications, and useful controls without opening another window.

![Dynamic Island in the top bar, showing music playback and coding activity beside the clock](review-assets/final-bar-island.png)

Dynamic Island is a native Qt Quick interface for **Omarchy and Hyprland**. Hover to preview the shared panel, pin Music or Agents when you want them nearby, and keep the island on the display that suits your setup. It stays within the top bar and leaves the rest of the desktop available to your work.

## What it brings together

| Area | What you can do |
| --- | --- |
| **Activity** | Follow local Codex, OpenCode, Command Code, Antigravity, and Hermes sessions, inspect their state, and pin an Agents panel. |
| **Music** | Control MPRIS players, browse saved EasyEffects output presets, and follow synced lyrics. Album artwork comes from local files. |
| **Notifications** | Review recent, unread, and attention items from Omarchy's notification service. Opening a preview selects the original notification for reading. |
| **Displays** | Arrange connected displays, stage a layout, then keep or revert it after the confirmation preview. Choose where the island appears. |
| **Controls** | Adjust volume and brightness, set a timer, and open settings for appearance, activity order, keyboard access, and reduced motion. |
| **Hardware** | On supported ASUS ROG Zephyrus G14 hardware, control keyboard lighting, the Slash light, and fan curves. |

Codex and Hermes status are read from local runtime data. Install the optional integrations for OpenCode, Command Code, and Antigravity separately. Other tools can report status through the local bridge.

## Use it

- **Hover** over the compact pill to preview the panel. Use **Pin** to keep Music or Agents open separately.

- **Settings** lets you choose the Dynamic Island or notch appearance, select a display or follow focus, and set a preferred or manual activity order.

- **Keyboard controls** let you move between controls with Tab and Shift+Tab, activate with Enter or Space, and close the panel with Escape.

- **Reduced motion** follows the shell's accessibility setting and can also be enabled in island settings.

The visibility shortcut is configurable in Settings. Display choices and preferences are saved locally and restored with the desktop.

## Install

### Requirements

- Omarchy running Hyprland, with `omarchy-shell`, `omarchy-plugin-catalog`, and `hyprctl` available.

- Python 3. The installer uses the standard library and needs no pip packages.

### Set up the island

```bash
git clone https://github.com/D-Flint/dynamic-island.git
cd dynamic-island
python install.py --restart-shell
```

The installer backs up the configuration it changes, installs the island and clock plugins, and validates the Hyprland configuration. If the desktop configuration fails to reload, it rolls back the changes it made. Backups are kept in `backups/`.

### Optional integrations

**Coding tools** — install local lifecycle integrations for OpenCode, Command Code, and Antigravity:

```bash
python install_harnesses.py
```

OpenCode 2 is the default. Use `--opencode-version 1` with older OpenCode installs. Restart an already running tool to load its integration.

**Audio presets** — install [EasyEffects](https://github.com/wwmm/easyeffects) 8.3 or newer and save output presets to use the Audio panel.

**ASUS hardware** — keyboard lighting, Slash lighting, and fan controls require supported ASUS ROG Zephyrus G14 (`GA403UV`) hardware and `asusctl` support. Optional key remapping and Hyprland bindings are documented in [HARDWARE.md](HARDWARE.md).

## Data and network use

- Coding integrations store local session identifiers, status, process identifiers, and timestamps. They do not store prompts, tool arguments, conversation output, or authentication data.

- Notification previews follow the existing notification service's delivery decisions. Opening a preview does not run the sender's default action.

- Synced lyrics use a bounded LRCLIB lookup. The lookup sends the track title, artist, and playback duration once per track. Lyrics are cached locally.

- The island does not poll a remote service for coding activity or media playback.

## Return to Omarchy's standard overlays

To switch back to Omarchy's standard OSD and notification overlays:

```bash
omarchy plugin disable d-flint.osd
omarchy plugin disable d-flint.notifications
omarchy plugin enable omarchy.osd
omarchy plugin enable omarchy.notifications
omarchy restart shell
```

This leaves the cloned plugins and island configuration in place, so you can enable them again later. Snapshots under `backups/` contain the pre-install copies of changed files for a manual restore.

## Development

Run the offline checks from the project directory:

```bash
python tools/check.py python
python tools/check.py node
python tools/check.py qml
```

For desktop-session checks, see the commands and scope documented in [FILE_TREE.md](FILE_TREE.md) and the targeted hardware guidance in [HARDWARE.md](HARDWARE.md).

| Path | Contents |
| --- | --- |
| [`src/`](src/) | Island shell, panels, activity models, controls, and translations |
| [`clock-host/`](clock-host/) | Separate clock and calendar plugin |
| [`tests/`](tests/) | Unit, Qt Quick, runtime, and desktop checks |
| [`tools/layout.py`](tools/layout.py) | Maps source files into the installed plugin layout |
| [`PRODUCT.md`](PRODUCT.md) · [`DESIGN.md`](DESIGN.md) | Product behavior and visual design constraints |
| [`memory/README.md`](memory/README.md) | Project status, decisions, and implementation history |
