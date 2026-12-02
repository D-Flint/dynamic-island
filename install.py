"""Install or update the Dynamic Island Omarchy plugins with reversible backups.

Stages Hyprland glass and display hooks, bootstraps or updates the cloned OSD,
notification, clock, and bar-widget host plugins, reloads shell configuration,
and rolls back to a timestamped backup if reload verification fails.
"""
from datetime import datetime
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

from tools.display_install import restore_display_hook, with_display_hook
from src.display.DisplayController import atomic_write
from tools.layout import CLOCK_HOST, GLASS_RULE, NOTIFICATION_SERVICE, PLUGIN_FILES, ROOT, copy_plugin

# Target plugin IDs, built-in Omarchy sources, and the UI revision expected after reload.
OSD_PLUGIN_ID = "d-flint.osd"
OSD_BUILTIN_ID = "omarchy.osd"
NOTIFICATIONS_PLUGIN_ID = "d-flint.notifications"
NOTIFICATIONS_BUILTIN_ID = "omarchy.notifications"
CLOCK_PLUGIN_ID = "d-flint.island-clock"
EXPECTED_UI_REVISION = 44


def replace_panel_entries(layout):
    """Rewrite built-in bar widget IDs in layout to island-aware hosts and return used mappings."""
    replacements = {
        "omarchy.elsewhen": "d-flint.island-elsewhen",
        "omarchy.weather": "d-flint.island-weather",
    }
    sources = {replacement: original for original, replacement in replacements.items()}
    needed = set()
    for entries in layout.values():
        for index, entry in enumerate(entries):
            if not isinstance(entry, (str, dict)):
                continue
            widget_id = entry if isinstance(entry, str) else entry.get("id")
            if not isinstance(widget_id, str):
                continue
            replacement = replacements.get(widget_id, widget_id)
            if replacement != widget_id:
                entries[index] = {**(entry if isinstance(entry, dict) else {}), "id": replacement}
            if replacement in sources:
                needed.add(replacement)
    return {sources[replacement]: replacement for replacement in sorted(needed)}


def prepare_panel_host(builtin, target, replacement, island_dir):
    """Wrap a built-in bar widget with HideOnIslandScreen so it hides on the island's monitor."""
    manifest = json.loads(Path(builtin["manifestPath"]).read_text())
    entry = Path(manifest["entryPoints"]["barWidget"])
    shutil.copytree(builtin["sourceDir"], target)
    wrapper = entry.with_name("IslandBarWidget.qml")
    (target / wrapper).write_text(
        'import "." as Native\n'
        f'import "../{island_dir}/bar-state" as IslandBar\n\n'
        f'Native.{entry.stem} {{\n'
        '  id: root\n'
        '  IslandBar.HideOnIslandScreen { widget: root }\n'
        '}\n'
    )
    manifest["id"] = replacement
    manifest["omarchy"] = {**manifest.get("omarchy", {}), "clonedFrom": builtin["id"]}
    manifest["entryPoints"]["barWidget"] = wrapper.as_posix()
    (target / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")


def load_builtin_catalog(check_output=subprocess.check_output):
    """Query omarchy-plugin-catalog and index first-party built-in plugins by ID."""
    catalog = json.loads(check_output(["omarchy-plugin-catalog"], text=True))
    return {entry["id"]: entry for entry in catalog if entry.get("firstParty")}


def bootstrap_plugin(builtin, target, plugin_id, *, entry_points=None, keep_loaded=None):
    """Clone a built-in Omarchy plugin directory into target with clonedFrom metadata."""
    manifest = json.loads(Path(builtin["manifestPath"]).read_text())
    with tempfile.TemporaryDirectory(prefix=f"island-bootstrap-{plugin_id}-") as directory:
        staging = Path(directory)
        shutil.copytree(builtin["sourceDir"], staging, dirs_exist_ok=True)
        manifest["id"] = plugin_id
        name = manifest.get("name") or plugin_id
        manifest["name"] = name if name.startswith("My ") else f"My {name}"
        # Match `omarchy plugin clone` metadata so PluginRegistry routes built-in IPC
        # calls to our clone and can restore the built-in if disabled later.
        omarchy_meta = dict(manifest.get("omarchy") or {})
        omarchy_meta.pop("clonePaths", None)
        omarchy_meta["clonedFrom"] = builtin["id"]
        manifest["omarchy"] = omarchy_meta
        if keep_loaded is not None:
            manifest["keepLoaded"] = keep_loaded
        if entry_points:
            manifest["entryPoints"] = {**(manifest.get("entryPoints") or {}), **entry_points}
        (staging / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
        target.mkdir(parents=True, exist_ok=True)
        shutil.copytree(staging, target, dirs_exist_ok=True)


def activate_cloned_plugins(config):
    """Enable cloned OSD and notification plugins in shell.json while disabling built-ins."""
    # omarchy-shell ignores user shell.json unless version == 1.
    config.setdefault("version", 1)
    plugins = config.get("plugins")
    if not isinstance(plugins, list):
        plugins = []
        config["plugins"] = plugins
    disabled = list(config.get("disabledPlugins")) if isinstance(config.get("disabledPlugins"), list) else []
    restores = list(config.get("cloneSourceRestores")) if isinstance(config.get("cloneSourceRestores"), list) else []

    for clone_id, builtin_id in (
        (OSD_PLUGIN_ID, OSD_BUILTIN_ID),
        (NOTIFICATIONS_PLUGIN_ID, NOTIFICATIONS_BUILTIN_ID),
    ):
        disabled = [entry for entry in disabled if entry != clone_id]
        already_listed = any(
            entry == clone_id or (isinstance(entry, dict) and entry.get("id") == clone_id)
            for entry in plugins
        )
        if not already_listed:
            plugins.append({"id": clone_id})
        # Record cloneSourceRestores alongside disabledPlugins so disabling the clone
        # through `omarchy plugin disable` re-enables the built-in cleanly.
        if builtin_id not in disabled:
            disabled.append(builtin_id)
            if clone_id not in restores:
                restores.append(clone_id)

    if disabled:
        config["disabledPlugins"] = disabled
    else:
        config.pop("disabledPlugins", None)
    if restores:
        config["cloneSourceRestores"] = restores
    else:
        config.pop("cloneSourceRestores", None)


def _create_backup_dir(backup_root):
    """Create a unique timestamped backup directory under backup_root."""
    now = datetime.now()
    for candidate_name in (
        now.strftime("%Y%m%d-%H%M%S"),
        now.strftime("%Y%m%d-%H%M%S-%f"),
    ):
        candidate = backup_root / candidate_name
        try:
            candidate.mkdir(parents=True)
            return candidate
        except FileExistsError:
            continue
    return Path(tempfile.mkdtemp(prefix=now.strftime("%Y%m%d-%H%M%S-"), dir=backup_root))


def install_island(
    *,
    home=None,
    backup_root=None,
    restart_shell=False,
    clock_format=None,
    default_shell_config=None,
    runner=subprocess.run,
    check_output=subprocess.check_output,
    sleep=time.sleep,
):
    """Install Dynamic Island plugins, bar widgets, and Hyprland hooks with rollback."""
    # Resolve target config/plugin paths and snapshot current island state and display hooks.
    home = Path(home) if home is not None else Path.home()
    backup_root = Path(backup_root) if backup_root is not None else ROOT / "backups"

    plugins_dir = home / ".config/omarchy/plugins"
    plugin = plugins_dir / OSD_PLUGIN_ID
    notifications_plugin = plugins_dir / NOTIFICATIONS_PLUGIN_ID
    notification_service = notifications_plugin / "Service.qml"
    clock_host = plugins_dir / CLOCK_PLUGIN_ID
    shell_config = home / ".config/omarchy/shell.json"
    appearance = home / ".config/hypr/looknfeel.lua"
    hyprland_config = appearance.with_name("hyprland.lua")

    try:
        original_state = json.loads(
            check_output(["omarchy-shell", "island", "state"], text=True, stderr=subprocess.DEVNULL)
        )
    except Exception:
        original_state = {"style": "island", "display": "follow"}

    display_config = with_display_hook(hyprland_config.read_text(), plugin)

    # Record pre-existing state before touching disk so backups never crash on missing
    # files and rollback cleanly removes newly bootstrapped plugin directories.
    osd_existed = plugin.exists()
    osd_manifest_existed = (plugin / "manifest.json").exists()
    need_osd_bootstrap = not osd_manifest_existed

    notifications_existed = notifications_plugin.exists()
    notifications_manifest_existed = (notifications_plugin / "manifest.json").exists()
    notifications_service_existed = notification_service.exists()
    need_notifications_bootstrap = (not notifications_manifest_existed) or (not notifications_service_existed)

    # Load or initialize shell.json, enable cloned plugins, and migrate bar widget entries.
    shell_config_existed = shell_config.exists()
    if shell_config_existed:
        config = json.loads(shell_config.read_text())
    else:
        source_default = (
            Path(default_shell_config)
            if default_shell_config is not None
            else Path(os.environ.get("OMARCHY_PATH", "/usr/share/omarchy")) / "config/omarchy/shell.json"
        )
        if source_default.exists():
            config = json.loads(source_default.read_text())
        else:
            config = {"version": 1, "bar": {"layout": {"center": []}}, "plugins": []}

    activate_cloned_plugins(config)
    layout = config.setdefault("bar", {}).setdefault("layout", {})
    center = layout.setdefault("center", [])
    for index, entry in enumerate(center):
        widget_id = entry if isinstance(entry, str) else entry.get("id")
        if widget_id == "omarchy.clock" or (widget_id == CLOCK_PLUGIN_ID and clock_format):
            center[index] = {**(entry if isinstance(entry, dict) else {}), "id": CLOCK_PLUGIN_ID}
            if clock_format:
                center[index]["format"] = clock_format
    panel_replacements = replace_panel_entries(layout)

    # Resolve all needed built-in plugins up front so a catalog failure aborts
    # before writing backups or modifying any user configuration.
    builtins = {}
    needed_builtins = set(panel_replacements)
    if need_osd_bootstrap:
        needed_builtins.add(OSD_BUILTIN_ID)
    if need_notifications_bootstrap:
        needed_builtins.add(NOTIFICATIONS_BUILTIN_ID)
    if needed_builtins:
        builtins = load_builtin_catalog(check_output=check_output)
        missing_builtins = sorted(builtin_id for builtin_id in needed_builtins if builtin_id not in builtins)
        if missing_builtins:
            raise RuntimeError(
                "Missing built-in Omarchy plugin(s) in catalog: " + ", ".join(missing_builtins)
            )

    # Snapshot existing plugin files, Hyprland configs, shell.json, and panel hosts before writing.
    backup = _create_backup_dir(backup_root)
    if osd_existed:
        for name in PLUGIN_FILES:
            target = plugin / name
            if target.exists():
                saved = backup / name
                saved.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(target, saved)
    shutil.copy2(appearance, backup / "looknfeel.lua")
    shutil.copy2(hyprland_config, backup / "hyprland.lua")
    if notifications_existed:
        if need_notifications_bootstrap:
            shutil.copytree(notifications_plugin, backup / "notifications-plugin")
        elif notification_service.exists():
            shutil.copy2(notification_service, backup / "Notifications.qml")
    if shell_config_existed:
        shutil.copy2(shell_config, backup / "shell.json")
    if clock_host.exists():
        shutil.copytree(clock_host, backup / "clock-host")
    for replacement in panel_replacements.values():
        host = plugins_dir / replacement
        if host.exists():
            shutil.copytree(host, backup / replacement)

    def rollback(*, reload_shell=False):
        """Restore backed-up configs/plugins, remove newly created files, and reload Hyprland/shell."""
        if shell_config_existed:
            shutil.copy2(backup / "shell.json", shell_config)
        else:
            shell_config.unlink(missing_ok=True)

        shutil.rmtree(clock_host, ignore_errors=True)
        if (backup / "clock-host").exists():
            shutil.copytree(backup / "clock-host", clock_host, dirs_exist_ok=True)

        for replacement in panel_replacements.values():
            host = plugins_dir / replacement
            shutil.rmtree(host, ignore_errors=True)
            if (backup / replacement).exists():
                shutil.copytree(backup / replacement, host)

        # Restore hyprland.lua and its sourced hooks before removing a freshly
        # bootstrapped plugin directory so hyprctl reload never reads missing paths.
        restore_display_hook(hyprland_config, backup, plugin)
        shutil.copy2(backup / "looknfeel.lua", appearance)

        if not osd_existed:
            shutil.rmtree(plugin, ignore_errors=True)
        else:
            for name in PLUGIN_FILES:
                if (backup / name).exists():
                    target = plugin / name
                    target.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(backup / name, target)
                else:
                    (plugin / name).unlink(missing_ok=True)
            if not osd_manifest_existed:
                (plugin / "manifest.json").unlink(missing_ok=True)

        if not notifications_existed:
            shutil.rmtree(notifications_plugin, ignore_errors=True)
        elif (backup / "notifications-plugin").exists():
            shutil.rmtree(notifications_plugin, ignore_errors=True)
            shutil.copytree(backup / "notifications-plugin", notifications_plugin)
        elif (backup / "Notifications.qml").exists():
            shutil.copy2(backup / "Notifications.qml", notification_service)
        else:
            notification_service.unlink(missing_ok=True)

        runner(["hyprctl", "reload"], check=True)
        if reload_shell:
            runner(["omarchy-shell", "shell", "reloadConfig"], check=False)
            runner(["omarchy-shell", "shell", "rescanPlugins"], check=False)

    # Prepare the glass rule block in looknfeel.lua before staging plugins and Hyprland hooks.
    plugins_dir.mkdir(parents=True, exist_ok=True)

    begin = "-- BEGIN dynamic-island glass"
    end = "-- END dynamic-island glass"
    text = appearance.read_text()
    block = begin + "\n" + GLASS_RULE.read_text() + end
    if begin in text and end in text:
        start = text.index(begin)
        finish = text.index(end, start) + len(end)
        text = text[:start] + block + text[finish:]
    else:
        text = text.rstrip() + "\n\n" + block + "\n"

    # Phase 1: Bootstrap missing plugin clones and apply Hyprland glass/display hooks.
    try:
        if need_osd_bootstrap:
            bootstrap_plugin(
                builtins[OSD_BUILTIN_ID],
                plugin,
                OSD_PLUGIN_ID,
                entry_points={"panel": "Osd.qml"},
                keep_loaded=True,
            )
        if need_notifications_bootstrap:
            bootstrap_plugin(
                builtins[NOTIFICATIONS_BUILTIN_ID],
                notifications_plugin,
                NOTIFICATIONS_PLUGIN_ID,
                entry_points={"service": "Service.qml"},
                keep_loaded=True,
            )

        appearance.write_text(text)
        # Install the files hyprland.lua sources before enabling its capture blocks.
        plugin.mkdir(parents=True, exist_ok=True)
        for name in ("DisplayRules.lua", "DisplayController.py"):
            shutil.copy2(PLUGIN_FILES[name], plugin / name)

        atomic_write(hyprland_config, display_config)
        runner(["hyprctl", "reload"], check=True)
        errors = check_output(["hyprctl", "configerrors"], text=True).strip()
        if errors:
            raise RuntimeError("Hyprland rejected the Island configuration: " + errors)
    except (OSError, RuntimeError, subprocess.SubprocessError):
        rollback(reload_shell=False)
        raise

    # Phase 2: Copy Dynamic Island sources, panel wrappers, and updated shell.json, then reload.
    try:
        # Supporting files first; QML is copied last and hot-reloads the plugin.
        copy_plugin(plugin)
        shutil.copy2(NOTIFICATION_SERVICE, notification_service)
        shutil.copytree(CLOCK_HOST, clock_host, dirs_exist_ok=True)
        if panel_replacements:
            with tempfile.TemporaryDirectory(prefix="island-bar-widgets-") as directory:
                staging = Path(directory)
                for original, replacement in panel_replacements.items():
                    prepare_panel_host(builtins[original], staging / replacement, replacement, plugin.name)
                for replacement in panel_replacements.values():
                    shutil.copytree(staging / replacement, plugins_dir / replacement, dirs_exist_ok=True)

        shell_config.parent.mkdir(parents=True, exist_ok=True)
        atomic_write(shell_config, json.dumps(config, indent=2) + "\n")
        runner(["omarchy-shell", "shell", "reloadConfig"], check=True)
        runner(["omarchy-shell", "shell", "rescanPlugins"], check=True)
        if restart_shell:
            runner(["omarchy", "restart", "shell"], check=True)
    except (OSError, RuntimeError, subprocess.SubprocessError):
        rollback(reload_shell=True)
        raise

    # Phase 3: Poll until the reloaded plugin reports EXPECTED_UI_REVISION, then restore style.
    for _attempt in range(30):
        sleep(0.25)
        state = runner(["omarchy-shell", "island", "state"], capture_output=True, text=True)
        if state.returncode != 0:
            continue
        try:
            state_data = json.loads(state.stdout)
        except (json.JSONDecodeError, TypeError, ValueError):
            continue
        if isinstance(state_data, dict) and state_data.get("uiRevision") == EXPECTED_UI_REVISION:
            for _retry in range(10):
                try:
                    result = check_output(
                        ["omarchy-shell", "island", "setStyle", original_state.get("style", "island")],
                        text=True,
                    )
                    if result.strip() == "ok":
                        break
                except Exception:
                    pass
                sleep(0.2)
            runner(["omarchy-shell", "island", "collapse"], check=True)
            print("Installed; backup:", backup)
            print(state.stdout.strip())
            return backup, state_data

    rollback(reload_shell=True)
    raise RuntimeError("Island did not reload; restored original files")


def main(argv=None):
    """Parse CLI arguments and run the Dynamic Island installer."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--restart-shell", action="store_true")
    parser.add_argument("--clock-format", help="Set the clock host format")
    args = parser.parse_args(argv)
    install_island(restart_shell=args.restart_shell, clock_format=args.clock_format)


if __name__ == "__main__":
    main()
