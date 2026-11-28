"""Test display transactions without changing the current desktop."""

from copy import deepcopy
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from DisplayController import Controller, DisplayError, TIMEOUT, overrides_for, read_saved, same_refresh_mode
from tools.display_install import with_display_hook


def output(name, x, identity=None, **fields):
    return dict(name=name, x=x, y=0, width=1600, height=1000, scale=1,
                refreshMode="1600x1000@60.000", refreshModes=["1600x1000@59.94", "1600x1000@60.00", "1600x1000@120.00"],
                transform=0, enabled=True, base_enabled=True, description=name,
                model=name, identity=identity or ("vendor", name, "serial"),
                internal=name.startswith("eDP"), mirror="", **fields)


class Desktop:
    def __init__(self, runtime):
        self.base = {"eDP-2": output("eDP-2", 0), "DP-3": output("DP-3", 1600)}
        self.live = deepcopy(self.base)
        self.rules_path = runtime / "runtime"
        self.closed = False
        self.ignore = False

    def inventory(self):
        return deepcopy(self.live)

    def lid_closed(self):
        return self.closed

    def apply(self, overlays, outputs):
        self.rules_path.touch()
        # Simulate a compositor that accepted the call but ignored one layout.
        if self.ignore:
            self.ignore = False
            return
        self.live = deepcopy(self.base)
        for name, fields in overlays.items():
            self.live[name].update(fields)

    def disconnect(self, name):
        del self.base[name]
        del self.live[name]


class DisplayControllerTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        self.path = root / "displays.json"
        self.desktop = Desktop(root)
        self.now = 100
        self.controller = self.new_controller()
        self.controller.refresh()

    def tick(self, duration):
        self.now += duration

    def new_controller(self):
        return Controller(self.desktop, self.path, lambda: self.now, self.tick)

    def preview(self, **edits):
        return self.controller.handle(dict(action="preview", generation=self.controller.generation(), edits=edits))

    def confirm(self, preview):
        return self.controller.handle(dict(action="confirm", token=preview["pending"]["token"]))

    def test_preview_persists_only_after_confirm_and_reload_restores(self):
        preview = self.preview(**{"DP-3": {"transform": 1, "x": 1700, "y": -50},
                                  "eDP-2": {"enabled": False}})
        self.assertEqual(preview["pending"]["seconds"], 15)
        self.assertFalse(self.path.exists())
        self.assertFalse(self.desktop.live["eDP-2"]["enabled"])
        self.confirm(preview)
        saved = read_saved(self.path)
        self.assertEqual(len(saved), 2)
        self.desktop.live = deepcopy(self.desktop.base)
        restarted = self.new_controller()
        restarted.refresh()
        self.assertEqual(self.desktop.live["DP-3"]["transform"], 1)
        self.assertEqual(self.desktop.live["DP-3"]["y"], -50)
        self.assertFalse(self.desktop.live["eDP-2"]["enabled"])

    def test_refresh_preview_readback_timeout_and_persistence(self):
        # Preserve fractional rates, resolution, and the pre-preview mode.
        self.assertTrue(same_refresh_mode("1600x1000@59.937", "1600x1000@59.94"))
        self.assertFalse(same_refresh_mode("1600x1000@60.000", "1600x1000@59.94"))
        self.assertFalse(same_refresh_mode("1600x900@59.937", "1600x1000@59.94"))
        with self.assertRaisesRegex(DisplayError, "current resolution"):
            self.preview(**{"DP-3": {"refreshMode": "1600x900@120.00"}})
        trial = self.preview(**{"DP-3": {"refreshMode": "1600x1000@120.00"}})
        self.assertEqual(self.desktop.live["DP-3"]["refreshMode"], "1600x1000@120.00")
        self.controller.handle(dict(action="revert", token=trial["pending"]["token"]))
        self.assertEqual(self.desktop.live["DP-3"]["refreshMode"], "1600x1000@60.000")
        self.desktop.ignore = True
        with self.assertRaisesRegex(DisplayError, "did not verify"):
            self.preview(**{"DP-3": {"refreshMode": "1600x1000@120.00"}})
        self.confirm(self.preview(**{"DP-3": {"refreshMode": "1600x1000@59.94"}}))
        self.desktop.live = deepcopy(self.desktop.base)
        restarted = self.new_controller()
        restarted.refresh()
        self.assertEqual(self.desktop.live["DP-3"]["refreshMode"], "1600x1000@59.94")

    def test_timeout_reverts_and_invalidates_token(self):
        preview = self.preview(**{"eDP-2": {"enabled": False}})
        self.tick(TIMEOUT)
        with self.assertRaisesRegex(DisplayError, "already ended"):
            self.confirm(preview)
        self.assertEqual(self.desktop.live, self.desktop.base)
        self.assertFalse(self.path.exists())

    def test_last_display_protection_and_overlap(self):
        with self.assertRaisesRegex(DisplayError, "at least one"):
            self.preview(**{"eDP-2": {"enabled": False}, "DP-3": {"enabled": False}})
        with self.assertRaisesRegex(DisplayError, "overlap"):
            self.preview(**{"DP-3": {"x": 1599, "y": 0}})
        self.assertFalse(self.desktop.rules_path.exists())

    def test_failed_readback_rolls_back(self):
        self.desktop.ignore = True
        with self.assertRaisesRegex(DisplayError, "did not verify"):
            self.preview(**{"DP-3": {"x": 1700, "y": -10}})
        self.assertIsNone(self.controller.preview)
        self.assertEqual(self.desktop.live, self.desktop.base)
        self.assertFalse(self.path.exists())

    def test_failed_persistence_leaves_preview_revertible(self):
        preview = self.preview(**{"eDP-2": {"enabled": False}})
        with patch("DisplayController.atomic_write", side_effect=OSError("disk full")):
            with self.assertRaisesRegex(OSError, "disk full"):
                self.confirm(preview)
        self.controller.handle(dict(action="revert", token=preview["pending"]["token"]))
        self.assertTrue(self.desktop.live["eDP-2"]["enabled"])

    def test_unplug_cancels_preview(self):
        self.preview(**{"eDP-2": {"enabled": False}})
        self.desktop.disconnect("DP-3")
        self.controller.refresh()
        self.assertIsNone(self.controller.preview)
        self.assertTrue(self.desktop.live["eDP-2"]["enabled"])

    def test_fallback_after_unplug_and_on_startup_restores_saved_layout(self):
        self.confirm(self.preview(**{"eDP-2": {"enabled": False}}))
        self.desktop.disconnect("DP-3")
        self.controller.refresh()
        self.assertEqual(self.controller.state()["fallback"], "eDP-2")
        self.assertTrue(self.desktop.live["eDP-2"]["enabled"])
        restarted = self.new_controller()
        restarted.refresh()
        self.assertTrue(self.desktop.live["eDP-2"]["enabled"])
        self.desktop.base["DP-3"] = output("DP-3", 1600)
        self.desktop.live["DP-3"] = deepcopy(self.desktop.base["DP-3"])
        self.tick(4)
        restarted.refresh()
        self.assertFalse(self.desktop.live["eDP-2"]["enabled"])
        self.assertTrue(self.desktop.live["DP-3"]["enabled"])

    def test_lid_prefers_usable_external_then_recovers_internal(self):
        self.desktop.closed = True
        self.controller.refresh()
        self.assertFalse(self.desktop.live["eDP-2"]["enabled"])
        self.assertTrue(self.desktop.live["DP-3"]["enabled"])
        self.desktop.disconnect("DP-3")
        self.tick(4)
        self.controller.refresh()
        self.assertTrue(self.desktop.live["eDP-2"]["enabled"])

    def test_unique_hardware_follows_port_and_duplicate_matches_exact_connector(self):
        identity = ("vendor", "model", "serial")
        other = ("vendor", "different", "serial")
        saved = [{"identity": list(identity), "connector": "DP-3", "fields": {"enabled": False}}]
        self.assertEqual(list(overrides_for(saved, {"DP-4": output("DP-4", 0, identity)})), ["DP-4"])
        self.assertEqual(list(overrides_for(saved, {"DP-3": output("DP-3", 0, other)})), [])
        duplicates = {name: output(name, 0, identity) for name in ("DP-3", "DP-4")}
        self.assertEqual(list(overrides_for(saved, duplicates)), ["DP-3"])
        saved[0]["ambiguous"] = True
        self.assertEqual(overrides_for(saved, {"DP-4": duplicates["DP-4"]}), {})

    def test_hook_markers_are_idempotent(self):
        base = '-- custom configuration\nrequire("hypr.monitors")\n'
        installed = with_display_hook(base, Path("/tmp/plugin's files"))
        self.assertEqual(with_display_hook(installed, Path("/tmp/plugin's files")), installed)
        self.assertIn(base, installed)
        self.assertLess(installed.index("capture"), installed.index(base))
        self.assertGreater(installed.index("apply"), installed.index(base))


if __name__ == "__main__":
    unittest.main()
