"""Install the reversible capture blocks around the user's Hyprland Lua config.

Used by install.py to wrap hyprland.lua with DisplayRules/DisplayController
hooks and restore the original config cleanly during rollback.
"""

from pathlib import Path
import re
import shlex

from src.display.DisplayController import lua_string


def with_display_hook(config, plugin):
    """Wrap Hyprland Lua config with capture and apply blocks around user rules."""
    # Wrap the entire config to capture defaults, connector rules, and the last
    # user or Omarchy toggle. Keep the user's Lua byte-for-byte between markers.
    begin, end = "-- BEGIN dynamic-island display", "-- END dynamic-island display"
    for part in ("capture", "apply"):
        prefix, suffix = f"{begin} {part}\n", f"{end} {part}\n"
        if config.count(prefix) != config.count(suffix) or config.count(prefix) > 1:
            raise ValueError(f"Incomplete Dynamic Island display {part} block.")
        config = re.sub(re.escape(prefix) + r".*?" + re.escape(suffix), "", config, flags=re.DOTALL)
    path = plugin / "DisplayRules.lua"
    controller = shlex.quote(str(plugin / "DisplayController.py"))
    return (
        f"{begin} capture\n"
        f"local dynamic_island_display_finish = dofile({lua_string(str(path))})\n"
        f"{end} capture\n"
        + config.rstrip("\n") + "\n"
        f"{begin} apply\n"
        f"dynamic_island_display_finish({lua_string(controller)})\n"
        f"{end} apply\n"
    )


def restore_display_hook(config: Path, backup: Path, plugin: Path):
    """Restore hyprland.lua and DisplayRules/DisplayController files from backup."""
    # Restore the config first so a subsequent reload can't source a removed file.
    config.write_bytes((backup / "hyprland.lua").read_bytes())
    for name in ("DisplayRules.lua", "DisplayController.py"):
        target = plugin / name
        saved = backup / name
        if saved.exists():
            target.write_bytes(saved.read_bytes())
        else:
            target.unlink(missing_ok=True)
