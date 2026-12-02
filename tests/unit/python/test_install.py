"""Unit tests for fresh-install bootstrap, idempotent updates, and rollback in install.py."""

import json
from pathlib import Path
import subprocess
import tempfile
import unittest

import install
from tools.layout import NOTIFICATION_SERVICE, PLUGIN_FILES


class InstallTests(unittest.TestCase):
    """Integration tests for install_island() using synthetic plugin catalogs and command doubles."""

    def _create_builtin_catalog(self, root: Path):
        """Create synthetic first-party Omarchy plugins under root and return catalog entries."""
        builtins_dir = root / "omarchy-builtins"

        def write_builtin(plugin_id, name, kinds, entry_points, files):
            """Write a synthetic built-in manifest and files and return its catalog dict."""
            plugin_dir = builtins_dir / plugin_id
            plugin_dir.mkdir(parents=True, exist_ok=True)
            manifest = {
                "schemaVersion": 1,
                "id": plugin_id,
                "name": name,
                "version": "1.0.0",
                "kinds": kinds,
                "entryPoints": entry_points,
            }
            manifest_path = plugin_dir / "manifest.json"
            manifest_path.write_text(json.dumps(manifest, indent=2) + "\n")
            for rel, content in files.items():
                target = plugin_dir / rel
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(content)
            return {
                "id": plugin_id,
                "name": name,
                "kinds": kinds,
                "firstParty": True,
                "manifestPath": str(manifest_path),
                "sourceDir": str(plugin_dir),
                "entryPoints": entry_points,
            }

        return [
            write_builtin(
                "omarchy.osd",
                "On-screen display",
                ["panel"],
                {"panel": "Osd.qml"},
                {"Osd.qml": "// stock osd\n", "OsdModel.js": "// stock model\n"},
            ),
            write_builtin(
                "omarchy.notifications",
                "Notifications",
                ["service"],
                {"service": "Service.qml"},
                {"Service.qml": "// stock service\n", "Toast.qml": "// stock toast\n"},
            ),
            write_builtin(
                "omarchy.elsewhen",
                "Elsewhen",
                ["bar-widget"],
                {"barWidget": "Panel.qml"},
                {"Panel.qml": "// stock elsewhen\n"},
            ),
            write_builtin(
                "omarchy.weather",
                "Weather",
                ["bar-widget"],
                {"barWidget": "BarWidget.qml"},
                {"BarWidget.qml": "// stock weather\n"},
            ),
        ]

    def _create_user_configs(self, home: Path, *, write_shell_json=True):
        """Create stock Hyprland and optional shell.json files under a temp home directory."""
        hypr_dir = home / ".config/hypr"
        hypr_dir.mkdir(parents=True, exist_ok=True)
        looknfeel = hypr_dir / "looknfeel.lua"
        hyprland = hypr_dir / "hyprland.lua"
        looknfeel.write_text("-- stock looknfeel\nhl.config({})\n")
        hyprland.write_text("-- stock hyprland\nrequire(\"hypr.monitors\")\n")

        shell_config_data = {
            "version": 1,
            "bar": {
                "position": "top",
                "layout": {
                    "center": [{"id": "omarchy.clock", "format": "dddd HH:mm"}],
                    "centerEnd": [{"id": "omarchy.elsewhen"}, {"id": "omarchy.weather"}],
                },
            },
            "plugins": [],
        }
        shell_json = home / ".config/omarchy/shell.json"
        if write_shell_json:
            shell_json.parent.mkdir(parents=True, exist_ok=True)
            shell_json.write_text(json.dumps(shell_config_data, indent=2) + "\n")
        return looknfeel, hyprland, shell_json, shell_config_data

    def _make_mocks(
        self,
        catalog,
        *,
        config_errors="",
        state_revision=install.EXPECTED_UI_REVISION,
        state_returncode=0,
    ):
        """Build deterministic runner and check_output doubles recording executed commands."""
        calls = []

        def check_output(cmd, **kwargs):
            """Mock subprocess.check_output responses for plugin catalog, configerrors, and island state."""
            calls.append(("check_output", list(cmd)))
            if cmd == ["omarchy-plugin-catalog"]:
                return json.dumps(catalog)
            if cmd == ["hyprctl", "configerrors"]:
                return config_errors
            if cmd == ["omarchy-shell", "island", "state"]:
                raise subprocess.CalledProcessError(1, cmd)
            if cmd[:3] == ["omarchy-shell", "island", "setStyle"]:
                return "ok\n"
            raise AssertionError(f"Unexpected check_output call: {cmd}")

        def runner(cmd, **kwargs):
            """Mock subprocess.run calls and return configurable island state revision/exit codes."""
            calls.append(("run", list(cmd)))
            if cmd == ["omarchy-shell", "island", "state"]:
                stdout = json.dumps({"uiRevision": state_revision, "style": "island"}) if state_returncode == 0 else ""
                return subprocess.CompletedProcess(cmd, state_returncode, stdout=stdout, stderr="")
            return subprocess.CompletedProcess(cmd, 0, stdout="", stderr="")

        return calls, runner, check_output

    def test_fresh_install_bootstraps_plugins_and_activates_shell_config(self):
        """Verify fresh install clones builtins, installs plugins, patches Hyprland/shell.json, and reloads in order."""
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            home = root / "home"
            backup_root = root / "backups"
            catalog = self._create_builtin_catalog(root)
            looknfeel, hyprland, shell_json, _ = self._create_user_configs(home)
            calls, runner, check_output = self._make_mocks(catalog)

            backup, state = install.install_island(
                home=home,
                backup_root=backup_root,
                clock_format="ddd HH:mm",
                runner=runner,
                check_output=check_output,
                sleep=lambda _: None,
            )

            self.assertEqual(state["uiRevision"], install.EXPECTED_UI_REVISION)
            self.assertTrue(backup.is_dir())

            # Seed pre-existing custom OSD, notification, and clock plugin directories.
            plugins_dir = home / ".config/omarchy/plugins"
            osd_dir = plugins_dir / "d-flint.osd"
            osd_manifest = json.loads((osd_dir / "manifest.json").read_text())
            self.assertEqual(osd_manifest["id"], "d-flint.osd")
            self.assertEqual(osd_manifest["omarchy"]["clonedFrom"], "omarchy.osd")
            self.assertTrue(osd_manifest["keepLoaded"])
            self.assertEqual(osd_manifest["entryPoints"]["panel"], "Osd.qml")
            self.assertEqual((osd_dir / "Osd.qml").read_bytes(), PLUGIN_FILES["Osd.qml"].read_bytes())
            self.assertTrue((osd_dir / "DisplayRules.lua").is_file())
            self.assertTrue((osd_dir / "DisplayController.py").is_file())

            notif_dir = plugins_dir / "d-flint.notifications"
            notif_manifest = json.loads((notif_dir / "manifest.json").read_text())
            self.assertEqual(notif_manifest["id"], "d-flint.notifications")
            self.assertEqual(notif_manifest["omarchy"]["clonedFrom"], "omarchy.notifications")
            self.assertEqual(notif_manifest["entryPoints"]["service"], "Service.qml")
            self.assertTrue((notif_dir / "Toast.qml").is_file())
            self.assertEqual((notif_dir / "Service.qml").read_bytes(), NOTIFICATION_SERVICE.read_bytes())

            self.assertTrue((plugins_dir / "d-flint.island-clock/manifest.json").is_file())
            self.assertTrue((plugins_dir / "d-flint.island-elsewhen/IslandBarWidget.qml").is_file())
            self.assertTrue((plugins_dir / "d-flint.island-weather/IslandBarWidget.qml").is_file())

            # Verify shell.json plugin registration, disabled builtins, bar layout migration, and Hyprland hooks.
            updated_shell = json.loads(shell_json.read_text())
            self.assertEqual(updated_shell["version"], 1)
            self.assertEqual(
                [entry["id"] for entry in updated_shell["plugins"]],
                ["d-flint.osd", "d-flint.notifications"],
            )
            self.assertEqual(updated_shell["disabledPlugins"], ["omarchy.osd", "omarchy.notifications"])
            self.assertEqual(updated_shell["cloneSourceRestores"], ["d-flint.osd", "d-flint.notifications"])
            self.assertEqual(
                updated_shell["bar"]["layout"]["center"][0],
                {"id": "d-flint.island-clock", "format": "ddd HH:mm"},
            )
            self.assertEqual(
                [entry["id"] for entry in updated_shell["bar"]["layout"]["centerEnd"]],
                ["d-flint.island-elsewhen", "d-flint.island-weather"],
            )

            self.assertIn("-- BEGIN dynamic-island glass", looknfeel.read_text())
            self.assertIn("-- BEGIN dynamic-island display capture", hyprland.read_text())

            run_cmds = [cmd for kind, cmd in calls if kind == "run"]
            self.assertIn(["hyprctl", "reload"], run_cmds)
            self.assertLess(
                run_cmds.index(["omarchy-shell", "shell", "reloadConfig"]),
                run_cmds.index(["omarchy-shell", "shell", "rescanPlugins"]),
            )
            self.assertIn(["omarchy-shell", "island", "collapse"], run_cmds)

    def test_fresh_install_without_existing_shell_json_seeds_and_rolls_back(self):
        """Verify missing shell.json is seeded from default_shell_config and deleted on failed rollback."""
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            home = root / "home"
            backup_root = root / "backups"
            catalog = self._create_builtin_catalog(root)
            _, _, shell_json, stock_data = self._create_user_configs(home, write_shell_json=False)
            default_shell = root / "default-shell.json"
            default_shell.write_text(json.dumps(stock_data, indent=2) + "\n")

            _, runner, check_output = self._make_mocks(catalog)
            install.install_island(
                home=home,
                backup_root=backup_root,
                default_shell_config=default_shell,
                runner=runner,
                check_output=check_output,
                sleep=lambda _: None,
            )
            self.assertTrue(shell_json.is_file())
            seeded = json.loads(shell_json.read_text())
            self.assertEqual(seeded["version"], 1)
            self.assertEqual(seeded["bar"]["layout"]["center"][0]["id"], "d-flint.island-clock")

            # Also verify a failed install when shell.json did not exist beforehand removes it.
            home_fail = root / "home-fail"
            self._create_user_configs(home_fail, write_shell_json=False)
            _, fail_runner, fail_check_output = self._make_mocks(catalog, state_returncode=1)
            with self.assertRaises(RuntimeError):
                install.install_island(
                    home=home_fail,
                    backup_root=backup_root,
                    default_shell_config=default_shell,
                    runner=fail_runner,
                    check_output=fail_check_output,
                    sleep=lambda _: None,
                )
            self.assertFalse((home_fail / ".config/omarchy/shell.json").exists())
            self.assertFalse((home_fail / ".config/omarchy/plugins/d-flint.osd").exists())
            self.assertFalse((home_fail / ".config/omarchy/plugins/d-flint.notifications").exists())

    def test_fresh_install_rollback_on_shell_reload_timeout(self):
        """Verify failed UI revision readiness rolls back new plugins, restores configs, and triggers reloads."""
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            home = root / "home"
            backup_root = root / "backups"
            catalog = self._create_builtin_catalog(root)
            looknfeel, hyprland, shell_json, _ = self._create_user_configs(home)
            orig_looknfeel = looknfeel.read_bytes()
            orig_hyprland = hyprland.read_bytes()
            orig_shell = shell_json.read_bytes()

            calls, runner, check_output = self._make_mocks(catalog, state_revision=0)
            with self.assertRaises(RuntimeError):
                install.install_island(
                    home=home,
                    backup_root=backup_root,
                    runner=runner,
                    check_output=check_output,
                    sleep=lambda _: None,
                )

            # Confirm all newly created plugin directories were deleted and user configs restored.
            plugins_dir = home / ".config/omarchy/plugins"
            for plugin_id in (
                "d-flint.osd",
                "d-flint.notifications",
                "d-flint.island-clock",
                "d-flint.island-elsewhen",
                "d-flint.island-weather",
            ):
                self.assertFalse((plugins_dir / plugin_id).exists(), f"{plugin_id} should be removed")

            self.assertEqual(looknfeel.read_bytes(), orig_looknfeel)
            self.assertEqual(hyprland.read_bytes(), orig_hyprland)
            self.assertEqual(shell_json.read_bytes(), orig_shell)

            run_cmds = [cmd for kind, cmd in calls if kind == "run"]
            self.assertGreaterEqual(run_cmds.count(["hyprctl", "reload"]), 2)
            self.assertGreaterEqual(run_cmds.count(["omarchy-shell", "shell", "reloadConfig"]), 2)
            self.assertGreaterEqual(run_cmds.count(["omarchy-shell", "shell", "rescanPlugins"]), 2)

    def test_fresh_install_rollback_on_hyprland_config_error(self):
        """Verify Hyprland config errors abort installation and revert plugins and config files."""
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            home = root / "home"
            backup_root = root / "backups"
            catalog = self._create_builtin_catalog(root)
            looknfeel, hyprland, shell_json, _ = self._create_user_configs(home)
            orig_looknfeel = looknfeel.read_bytes()
            orig_hyprland = hyprland.read_bytes()
            orig_shell = shell_json.read_bytes()

            _, runner, check_output = self._make_mocks(catalog, config_errors="syntax error")
            with self.assertRaises(RuntimeError):
                install.install_island(
                    home=home,
                    backup_root=backup_root,
                    runner=runner,
                    check_output=check_output,
                    sleep=lambda _: None,
                )

            # Confirm cloned plugins were removed and original configs remain untouched.
            plugins_dir = home / ".config/omarchy/plugins"
            self.assertFalse((plugins_dir / "d-flint.osd").exists())
            self.assertFalse((plugins_dir / "d-flint.notifications").exists())
            self.assertEqual(looknfeel.read_bytes(), orig_looknfeel)
            self.assertEqual(hyprland.read_bytes(), orig_hyprland)
            self.assertEqual(shell_json.read_bytes(), orig_shell)

    def test_existing_install_reinstall_and_rollback_preserve_custom_state(self):
        """Verify reinstall skips builtin cloning and preserves custom manifests/files on both rollback and upgrade."""
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            home = root / "home"
            backup_root = root / "backups"
            looknfeel, hyprland, shell_json, _ = self._create_user_configs(home)

            # Seed pre-existing custom OSD, notification, and clock plugin directories.
            plugins_dir = home / ".config/omarchy/plugins"
            osd_dir = plugins_dir / "d-flint.osd"
            osd_dir.mkdir(parents=True)
            custom_osd_manifest = {
                "schemaVersion": 1,
                "id": "d-flint.osd",
                "name": "Custom OSD",
                "kinds": ["panel"],
                "keepLoaded": True,
                "entryPoints": {"panel": "Osd.qml"},
                "omarchy": {"clonedFrom": "omarchy.osd"},
            }
            (osd_dir / "manifest.json").write_text(json.dumps(custom_osd_manifest, indent=2) + "\n")
            (osd_dir / "Osd.qml").write_text("// previous installed osd\n")

            notif_dir = plugins_dir / "d-flint.notifications"
            notif_dir.mkdir(parents=True)
            custom_notif_manifest = {
                "schemaVersion": 1,
                "id": "d-flint.notifications",
                "name": "Custom Notifications",
                "kinds": ["service"],
                "keepLoaded": True,
                "entryPoints": {"service": "Service.qml"},
                "omarchy": {"clonedFrom": "omarchy.notifications"},
            }
            (notif_dir / "manifest.json").write_text(json.dumps(custom_notif_manifest, indent=2) + "\n")
            (notif_dir / "Service.qml").write_text("// previous installed service\n")

            clock_dir = plugins_dir / "d-flint.island-clock"
            clock_dir.mkdir(parents=True)
            (clock_dir / "manifest.json").write_text('{"id": "d-flint.island-clock"}\n')
            (clock_dir / "custom.txt").write_text("keep-on-rollback\n")

            existing_shell = {
                "version": 1,
                "bar": {
                    "layout": {
                        "center": [{"id": "d-flint.island-clock", "format": "HH:mm"}],
                        "centerEnd": [],
                    }
                },
                "plugins": [
                    {"id": "d-flint.background"},
                    {"id": "d-flint.osd"},
                    {"id": "d-flint.notifications"},
                ],
                "disabledPlugins": ["omarchy.background", "omarchy.osd", "omarchy.notifications"],
                "cloneSourceRestores": ["d-flint.background", "d-flint.osd", "d-flint.notifications"],
            }
            shell_json.write_text(json.dumps(existing_shell, indent=2) + "\n")

            # First verify rollback restores pre-existing files without deleting plugin dirs.
            orig_looknfeel = looknfeel.read_bytes()
            orig_hyprland = hyprland.read_bytes()
            orig_shell = shell_json.read_bytes()
            calls_fail, runner_fail, check_output_fail = self._make_mocks([], state_returncode=1)
            with self.assertRaises(RuntimeError):
                install.install_island(
                    home=home,
                    backup_root=backup_root,
                    runner=runner_fail,
                    check_output=check_output_fail,
                    sleep=lambda _: None,
                )
            self.assertNotIn(("check_output", ["omarchy-plugin-catalog"]), calls_fail)
            self.assertEqual((osd_dir / "Osd.qml").read_text(), "// previous installed osd\n")
            self.assertEqual((notif_dir / "Service.qml").read_text(), "// previous installed service\n")
            self.assertTrue((clock_dir / "custom.txt").is_file())
            self.assertEqual(looknfeel.read_bytes(), orig_looknfeel)
            self.assertEqual(hyprland.read_bytes(), orig_hyprland)
            self.assertEqual(shell_json.read_bytes(), orig_shell)

            # Now verify clean idempotent reinstall skips catalog and preserves custom manifest/plugins.
            calls_ok, runner_ok, check_output_ok = self._make_mocks([])
            install.install_island(
                home=home,
                backup_root=backup_root,
                runner=runner_ok,
                check_output=check_output_ok,
                sleep=lambda _: None,
            )
            self.assertNotIn(("check_output", ["omarchy-plugin-catalog"]), calls_ok)
            self.assertEqual(json.loads((osd_dir / "manifest.json").read_text())["name"], "Custom OSD")
            self.assertEqual(json.loads((notif_dir / "manifest.json").read_text())["name"], "Custom Notifications")
            # Preserve existing plugin registration order after idempotent reinstall.
            updated_shell = json.loads(shell_json.read_text())
            self.assertEqual(
                [entry["id"] for entry in updated_shell["plugins"]],
                ["d-flint.background", "d-flint.osd", "d-flint.notifications"],
            )

    def test_missing_builtin_in_catalog_fails_before_mutating_files(self):
        """Verify missing required builtins fail preflight before creating backups or touching user configs."""
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            home = root / "home"
            backup_root = root / "backups"
            looknfeel, hyprland, shell_json, _ = self._create_user_configs(home)
            orig_looknfeel = looknfeel.read_bytes()
            orig_hyprland = hyprland.read_bytes()
            orig_shell = shell_json.read_bytes()

            _, runner, check_output = self._make_mocks([])
            with self.assertRaises(RuntimeError):
                install.install_island(
                    home=home,
                    backup_root=backup_root,
                    runner=runner,
                    check_output=check_output,
                    sleep=lambda _: None,
                )

            self.assertFalse(backup_root.exists())
            self.assertFalse((home / ".config/omarchy/plugins").exists())
            self.assertEqual(looknfeel.read_bytes(), orig_looknfeel)
            self.assertEqual(hyprland.read_bytes(), orig_hyprland)
            self.assertEqual(shell_json.read_bytes(), orig_shell)


if __name__ == "__main__":
    unittest.main()
