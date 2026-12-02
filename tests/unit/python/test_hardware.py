"""Tests Hardware ASUS Aura/Slash/fan-curve validation, D-Bus isolation, readback verification, and presets."""
from copy import deepcopy
from contextlib import contextmanager
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import call, patch

import Hardware


def keyboard_snapshot():
    """Return a synthetic Aura keyboard status snapshot for mocked readbacks."""
    return {"keyboard": "/xyz/ljones/aura/19b6_5_4", "effect": "Static", "rgb": [255, 0, 128],
            "rgb2": [0, 0, 0], "speed": "Med", "brightness": 2}


def snapshot():
    """Return a combined synthetic ASUS keyboard and fan-profile status snapshot."""
    return {**keyboard_snapshot(), "effects": ["Static", "Breathe"],
            "profiles": {"Balanced": {"CPU": {"enabled": False, "points": [
                {"temp": t, "pwm": p} for t, p in zip(
                    [30, 40, 50, 60, 70, 80, 90, 100], [12, 43, 48, 58, 68, 94, 114, 140])]}}}}


class HardwareTests(unittest.TestCase):
    """Unit tests for Hardware request validation, D-Bus writes, Slash, and curve persistence."""

    def setUp(self):
        """Isolate XDG_STATE_HOME for keyboard intent and saved curve files."""
        # Bridge writes need a private state directory even when ASUS is mocked.
        directory = self.enterContext(tempfile.TemporaryDirectory())
        self.enterContext(patch.dict(os.environ, XDG_STATE_HOME=directory))

    def curve(self):
        """Build a valid Balanced CPU fan-curve request payload."""
        return {"action": "curve", "profile": "Balanced", "fan": "CPU",
                "points": deepcopy(snapshot()["profiles"]["Balanced"]["CPU"]["points"]), "enabled": False}

    def rgb(self):
        """Build a valid Static Aura RGB keyboard request payload."""
        return {"action": "rgb", "effect": "Static", "rgb": [255, 0, 128],
                "rgb2": [0, 0, 0], "speed": "Med", "brightness": 2}

    @contextmanager
    def keyboard_readbacks(self, *states):
        """Patch Aura device discovery and supply sequential keyboard_state readback snapshots."""
        # Leave full-status reads independently controllable for refresh checks.
        with patch.object(Hardware, "keyboard", return_value=keyboard_snapshot()["keyboard"]), \
                patch.object(Hardware, "keyboard_effects", return_value=["Static", "Breathe"]), \
                patch.object(Hardware, "keyboard_state", side_effect=states):
            yield

    def test_rejects_malformed_requests_before_daemon_access(self):
        """Verify malformed curve/RGB requests raise ValueError before querying the daemon."""
        requests = [{"action": "unknown"}, self.curve(), self.curve(), self.curve(), self.curve(), self.rgb(), self.rgb()]
        requests[1]["points"].pop()
        requests[2]["points"][2]["temp"] = 20
        requests[3]["points"][2]["pwm"] = 0
        requests[4]["points"][2]["temp"] = 101
        requests[5]["rgb"] = [0, 256, 0]
        requests[6]["brightness"] = True
        for request in requests:
            with self.subTest(request=request), patch.object(Hardware, "status") as status, \
                    patch.object(Hardware, "device_paths") as devices:
                with self.assertRaises(ValueError):
                    Hardware.execute(request)
                status.assert_not_called()
                devices.assert_not_called()

    def test_accepts_duplicate_temperature_points_from_firmware(self):
        """Verify non-decreasing duplicate temperature points from firmware pass validation."""
        request = self.curve()
        request["points"][7]["temp"] = 90
        self.assertEqual(Hardware.validate_request(request), "curve")

    def test_percentage_validation_keeps_native_animations_compatible(self):
        """Verify brightnessPercent rejects invalid numbers and non-Static effects without daemon calls."""
        for change in ({"brightnessPercent": True}, {"brightnessPercent": 37.5},
                       {"brightnessPercent": -1}, {"brightnessPercent": 101},
                       {"brightnessPercent": None}, {"brightnessPercent": 37, "effect": "Breathe"}):
            with self.subTest(change=change), patch.object(Hardware, "device_paths") as devices:
                with self.assertRaises(ValueError):
                    Hardware.execute(dict(self.rgb(), **change))
                devices.assert_not_called()
        self.assertEqual(Hardware.validate_request(dict(self.rgb(), effect="Breathe")), "rgb")

    def test_static_percentage_writes_verified_bytes_and_restores_unscaled_color(self):
        """Verify Static brightnessPercent scales RGB bytes on the wire while preserving unscaled intent."""
        for percent, channels, level in ((0, [255, 50, 128], 0), (1, [3, 1, 1], 3),
                                         (37, [94, 19, 47], 3), (100, [255, 50, 128], 3)):
            request = dict(self.rgb(), brightnessPercent=percent, rgb=[255, 50, 128])
            before = keyboard_snapshot()
            wire = dict(before, rgb=channels, brightness=level)
            full_status = {**snapshot(), **wire}
            with self.subTest(percent=percent), self.keyboard_readbacks(before, wire), \
                    patch.object(Hardware, "status", return_value=full_status), \
                    patch.object(Hardware, "backup", return_value="saved") as backup, \
                    patch.object(Hardware, "set_property") as write:
                result = Hardware.execute(request)["state"]
                self.assertEqual(result, dict(wire, rgb=request["rgb"], brightnessPercent=percent))
                self.assertEqual(write.call_args_list[0].args[6:9], tuple(channels))
                self.assertEqual(write.call_args_list[1].args[-1], level)
                backup.assert_called_once_with(before)
                # A fresh status request reads the same intent after reopening/restart.
                self.assertEqual(Hardware.execute({"action": "status"})["state"], {**full_status, **result})

    def test_external_change_overrides_saved_intent_and_legacy_write_clears_it(self):
        """Verify external brightness edits override saved intent and animated writes remove keyboard.json."""
        before = keyboard_snapshot()
        request = dict(self.rgb(), brightnessPercent=37)
        wire = dict(before, rgb=[94, 0, 47], brightness=3)
        external = dict(wire, brightness=1)
        animated = dict(before, effect="Breathe", brightness=1)
        with self.keyboard_readbacks(before, wire, external, animated), \
                patch.object(Hardware, "status", return_value=external), \
                patch.object(Hardware, "backup", return_value="saved"), patch.object(Hardware, "set_property") as write:
            Hardware.execute(request)
            self.assertEqual(Hardware.execute({"action": "status"})["state"], external)
            Hardware.execute(dict(self.rgb(), effect="Breathe", brightness=1))
            self.assertEqual(write.call_args_list[2].args[6:9], tuple(before["rgb"]))
            self.assertFalse((Hardware.state_directory() / "keyboard.json").exists())

    def test_static_shortcuts_step_from_native_and_saved_levels_without_rescaling_color(self):
        """Verify keyboard-step increments/decrements Static brightness cleanly across 0-100%."""
        current = snapshot()

        def write(path, interface, prop, signature, *values):
            """Apply simulated Aura D-Bus property writes onto the mutable snapshot."""
            if prop == "LedModeData":
                current["rgb"] = list(values[2:5])
            else:
                current["brightness"] = values[0]

        # Starting from native Medium, step through Off and back to the full color.
        with patch.object(Hardware, "keyboard", return_value=current["keyboard"]), \
                patch.object(Hardware, "keyboard_state", side_effect=lambda _: deepcopy(current)), \
                patch.object(Hardware, "set_property", side_effect=write) as setter, \
                patch.object(Hardware, "status") as full_status:
            for direction, expected in [("up", 77), *[("down", n) for n in range(67, 0, -10)],
                                        ("down", 0), ("down", 0), ("up", 10),
                                        *[("up", n) for n in range(20, 101, 10)], ("up", 100)]:
                with self.subTest(direction=direction, percent=expected):
                    result = Hardware.execute({"action": "keyboard-step", "direction": direction})
                    self.assertEqual(result["brightnessPercent"], expected)
                    self.assertEqual(Hardware.keyboard_intent(current)["rgb"], [255, 0, 128])
                    self.assertEqual(current["brightness"], 3 if expected else 0)
                    self.assertEqual(current["rgb"][0], (255 * expected + 50) // 100 if expected else 255)
            self.assertEqual(setter.call_count, 38)
            full_status.assert_not_called()

    def test_animated_shortcut_updates_only_native_brightness(self):
        """Verify keyboard-step on animated modes updates only native Brightness."""
        before = dict(snapshot(), effect="Breathe")
        with patch.object(Hardware, "keyboard", return_value=before["keyboard"]), \
                patch.object(Hardware, "keyboard_state", return_value=before), \
                patch.object(Hardware, "get", return_value=1), \
                patch.object(Hardware, "set_property") as write:
            result = Hardware.execute({"action": "keyboard-step", "direction": "down"})
            self.assertEqual(result["brightnessPercent"], 33)
            write.assert_called_once_with(before["keyboard"], Hardware.AURA_INTERFACE, "Brightness", "u", 1)

    def test_failed_readback_or_save_preserves_last_verified_intent_for_retry(self):
        """Verify failed readback or atomic write preserves the prior verified keyboard.json intent."""
        before = keyboard_snapshot()
        first = dict(self.rgb(), brightnessPercent=37)
        wire = dict(before, rgb=[94, 0, 47], brightness=3)
        retry = dict(self.rgb(), brightnessPercent=60)
        retry_wire = dict(before, rgb=[153, 0, 77], brightness=3)
        with self.keyboard_readbacks(before, wire, wire, wire, wire, retry_wire, retry_wire, retry_wire), \
                patch.object(Hardware, "backup", return_value="saved"), patch.object(Hardware, "set_property"):
            Hardware.execute(first)
            path = Hardware.state_directory() / "keyboard.json"
            saved = path.read_text()
            with self.assertRaisesRegex(RuntimeError, "did not retain"):
                Hardware.execute(retry)
            self.assertEqual(path.read_text(), saved)
            with patch.object(Path, "replace", side_effect=OSError("disk full")), self.assertRaises(OSError):
                Hardware.execute(retry)
            self.assertEqual(path.read_text(), saved)
            self.assertEqual(Hardware.execute(retry)["state"]["brightnessPercent"], 60)

    def test_rgb_reads_and_writes_only_the_builtin_keyboard(self):
        """Verify RGB updates target only the builtin keyboard path without touching fan/slash/telemetry."""
        path = keyboard_snapshot()["keyboard"]
        mode = [0, 0, [255, 0, 128], [0, 0, 0], "Med"]
        properties = {"SupportedBasicModes": [0], "LedModeData": mode, "Brightness": 2}
        with patch.object(Hardware, "device_paths", return_value=[path, "/xyz/ljones/aura/193b_6_5"]) as devices, \
                patch.object(Hardware, "get", side_effect=lambda _path, _iface, prop: properties[prop]) as read, \
                patch.object(Hardware, "backup", return_value="saved") as backup, \
                patch.object(Hardware, "set_property") as write, \
                patch.object(Hardware, "call") as fan_call, patch.object(Hardware, "slash_status") as slash, \
                patch.object(Hardware, "telemetry") as telemetry:
            self.assertEqual(Hardware.execute(self.rgb()), {"ok": True, "state": keyboard_snapshot(), "backup": "saved"})
            devices.assert_called_once_with()
            self.assertEqual(read.call_args_list, [call(path, Hardware.AURA_INTERFACE, prop) for prop in
                             ("SupportedBasicModes", "LedModeData", "Brightness", "LedModeData", "Brightness")])
            self.assertEqual(write.call_args_list[0].args,
                             (path, "xyz.ljones.Aura", "LedModeData",
                              "(uu(yyy)(yyy)ss)", 0, 0, 255, 0, 128, 0, 0, 0, "Med", "Right"))
            self.assertEqual(write.call_args_list[1].args,
                             (path, "xyz.ljones.Aura", "Brightness", "u", 2))
            backup.assert_called_once_with(keyboard_snapshot())
            fan_call.assert_not_called()
            slash.assert_not_called()
            telemetry.assert_not_called()

    def test_curve_preserves_raw_pwm_and_selected_profile_fan(self):
        """Verify fan-curve writes forward raw PWM/temp arrays to SetFanCurve without touching RGB."""
        request = self.curve()
        with patch.object(Hardware, "status", return_value=snapshot()), \
                patch.object(Hardware, "backup", return_value="saved"), \
                patch.object(Hardware, "set_property") as rgb_write, patch.object(Hardware, "call") as write:
            Hardware.execute(request)
            write.assert_called_once_with("SetFanCurve", "u(s(yyyyyyyy)(yyyyyyyy)b)",
                                          0, "CPU", 12, 43, 48, 58, 68, 94, 114, 140,
                                          30, 40, 50, 60, 70, 80, 90, 100, "false")
            rgb_write.assert_not_called()

    def test_bios_disables_only_selected_fan(self):
        """Verify firmware action disables custom curves only for the targeted profile and fan."""
        with patch.object(Hardware, "status", return_value=snapshot()), \
                patch.object(Hardware, "backup", return_value="saved"), patch.object(Hardware, "call") as write:
            Hardware.execute({"action": "firmware", "profile": "Balanced", "fan": "CPU"})
            write.assert_called_once_with("SetProfileFanCurveEnabled", "usb", 0, "CPU", "false")

    def test_unsupported_effect_and_fan_do_not_write(self):
        """Verify unsupported effects or unknown fans fail validation without backup or D-Bus writes."""
        with self.keyboard_readbacks(), patch.object(Hardware, "status", return_value=snapshot()), \
                patch.object(Hardware, "backup") as backup, patch.object(Hardware, "set_property") as write:
            for request in [dict(self.rgb(), effect="Pulse"), dict(self.curve(), fan="GPU")]:
                with self.assertRaises(ValueError):
                    Hardware.execute(request)
            backup.assert_not_called()
            write.assert_not_called()

    def test_backup_failure_prevents_writes(self):
        """Verify backup I/O errors abort before any D-Bus curve write occurs."""
        with patch.object(Hardware, "status", return_value=snapshot()), \
                patch.object(Hardware, "backup", side_effect=OSError("disk full")), \
                patch.object(Hardware, "call") as write, self.assertRaises(OSError):
            Hardware.execute(self.curve())
        write.assert_not_called()

    def test_acknowledged_but_unretained_write_is_not_reported_as_success(self):
        """Verify curve writes whose readback does not retain the change raise RuntimeError."""
        with patch.object(Hardware, "status", return_value=snapshot()), \
                patch.object(Hardware, "backup", return_value="saved"), \
                patch.object(Hardware, "call"), self.assertRaisesRegex(RuntimeError, "did not retain"):
            Hardware.execute(dict(self.curve(), enabled=True))

    def test_missing_or_ambiguous_keyboard_does_not_fall_back_to_other_aura(self):
        """Verify missing or duplicate builtin Aura paths raise RuntimeError instead of guessing."""
        for output in ["/xyz/ljones/aura/193b_6_5", "/xyz/ljones/aura/19b6_1\n/xyz/ljones/aura/19b6_2"]:
            with patch.object(Hardware, "run", return_value=output), self.assertRaises(RuntimeError):
                Hardware.keyboard()

    def test_slash_discovers_the_lid_device_and_reads_typed_properties(self):
        """Verify Slash discovery reads typed D-Bus properties and returns None when absent or ambiguous."""
        path = "/xyz/ljones/aura/193b_6_5"
        paths = [snapshot()["keyboard"], path]
        properties = {"Enabled": {"type": "b", "data": False},
                      "Brightness": {"type": "y", "data": 255},
                      "Mode": {"type": "y", "data": 0x10}}
        with patch.object(Hardware, "run", return_value=json.dumps({"data": [properties]})) as run:
            state = Hardware.slash_status(paths)
            self.assertEqual((state["path"], state["enabled"], state["brightness"], state["mode"]),
                             (path, False, 255, "Bounce"))
            self.assertIn("Static", state["modes"])
            run.assert_called_once_with("busctl", "--system", "--json=short", "call", Hardware.SERVICE, path,
                                        "org.freedesktop.DBus.Properties", "GetAll", "s", "xyz.ljones.Slash")
            # An absent interface, or more than one matching device, is unavailable.
            run.return_value = json.dumps({"data": [{}]})
            self.assertIsNone(Hardware.slash_status(paths))
            run.reset_mock()
            self.assertIsNone(Hardware.slash_status([paths[0]]))
            self.assertIsNone(Hardware.slash_status(paths + ["/xyz/ljones/aura/193b_6_6"]))
            run.assert_not_called()

    def test_slash_validates_before_daemon_access(self):
        """Verify invalid Slash settings/values/paths fail validation before inspecting devices."""
        with patch.object(Hardware, "device_paths") as paths:
            for setting, value in [("enabled", 1), ("brightness", True), ("brightness", 256),
                                   ("mode", "Strobe"), ("mode", []), ("path", "/xyz/ljones")]:
                with self.subTest(setting=setting, value=value), self.assertRaises(ValueError):
                    Hardware.execute({"action": "slash", "setting": setting, "value": value})
            paths.assert_not_called()

    def test_slash_writes_only_requested_property_and_verifies_readback(self):
        """Verify Slash writes only the requested D-Bus property, skips no-ops, and checks readback."""
        for key, value, prop, signature, wire in [("enabled", True, "Enabled", "b", True),
                                                  ("brightness", 64, "Brightness", "y", 64),
                                                  ("mode", "Static", "Mode", "y", 0x06)]:
            before = {"path": "/xyz/ljones/aura/193b_6_5", "enabled": key != "enabled",
                      "brightness": 255, "mode": "Bounce"}
            after = dict(before, **{key: value})
            request = {"action": "slash", "setting": key, "value": value}
            with self.subTest(setting=key), patch.object(Hardware, "device_paths", return_value=[before["path"]]), \
                    patch.object(Hardware, "slash_status", side_effect=[before, after, after, before, before]), \
                    patch.object(Hardware, "backup", return_value="saved") as backup, \
                    patch.object(Hardware, "set_property") as write, patch.object(Hardware, "status") as status:
                self.assertEqual(Hardware.execute(request)["slash"], after)
                write.assert_called_once_with(before["path"], "xyz.ljones.Slash", prop, signature, wire)
                self.assertEqual(Hardware.execute(request)["slash"], after)
                backup.assert_called_once_with({"slash": before})
                write.assert_called_once()
                with self.assertRaisesRegex(RuntimeError, "did not retain"):
                    Hardware.execute(request)
                status.assert_not_called()

    def test_slash_brightness_and_animation_require_power_on(self):
        """Verify Slash brightness/mode edits refuse to write while the Slash light is powered off."""
        before = {"path": "/xyz/ljones/aura/193b_6_5", "enabled": False, "brightness": 255, "mode": "Bounce"}
        with patch.object(Hardware, "device_paths", return_value=[before["path"]]), \
                patch.object(Hardware, "slash_status", return_value=before), \
                patch.object(Hardware, "backup") as backup, patch.object(Hardware, "set_property") as write:
            for setting, value in [("brightness", 106), ("mode", "Static")]:
                with self.assertRaisesRegex(ValueError, "Turn on the Slash light"):
                    Hardware.execute(dict(action="slash", setting=setting, value=value))
            backup.assert_not_called()
            write.assert_not_called()

    def test_copy_and_paste_preserve_raw_duty_without_daemon_access(self):
        """Verify fan-curve clipboard copy/paste round-trips raw points without daemon queries."""
        request = self.curve()
        with patch.object(Hardware, "status") as status, patch.object(Hardware, "subprocess") as process, patch.object(Hardware, "run") as clipboard:
            Hardware.execute(dict(request, action="copy"))
            arguments = process.run.call_args.args[0]
            self.assertEqual(arguments[:4], ["wl-copy", "--type", "text/plain", "--"])
            self.assertEqual(process.run.call_args.kwargs['stdout'], process.DEVNULL)
            clipboard.return_value = arguments[-1]
            result = Hardware.execute({"action": "paste", "profile": "Quiet", "fan": "GPU"})
            self.assertEqual(result["curve"], {key: request[key] for key in ("points", "enabled")})
            status.assert_not_called()

    def test_paste_rejects_invalid_documents_without_daemon_access(self):
        """Verify malformed, oversized, wrong-version, or non-monotonic clipboard curves fail validation."""
        valid = Hardware.curve_document(self.curve())
        invalid = ["", "not json", "[]", "{}", "x" * 16385,
                   json.dumps(dict(valid, version=2)), json.dumps(dict(valid, version=True)),
                   json.dumps(dict(valid, points=[None] * 8)),
                   json.dumps(dict(valid, enabled="true"))]
        decreasing = deepcopy(valid)
        decreasing["points"][2]["pwm"] = 0
        invalid.append(json.dumps(decreasing))
        with patch.object(Hardware, "status") as status:
            for value in invalid:
                with self.subTest(value=value[:100]), patch.object(Hardware, "run", return_value=value), self.assertRaises(ValueError):
                    Hardware.execute({"action": "paste", "profile": "Quiet", "fan": "GPU"})
            status.assert_not_called()

    def test_save_load_are_persistent_and_isolated_by_fan_profile(self):
        """Verify saved fan curves persist per profile/fan without contacting the daemon."""
        with tempfile.TemporaryDirectory() as directory, patch.dict(os.environ, XDG_STATE_HOME=directory), patch.object(Hardware, "status") as status:
            request = self.curve()
            result = Hardware.execute(dict(request, action="save"))
            path = Path(result["savedPath"])
            self.assertTrue(path.is_file())
            self.assertEqual(json.loads(path.read_text()), Hardware.curve_document(request))
            loaded = Hardware.execute(dict(request, action="load"))
            self.assertEqual(loaded["curve"]["points"], request["points"])
            for change in ({"profile": "Quiet"}, {"fan": "GPU"}):
                with self.assertRaisesRegex(ValueError, "No saved curve"):
                    Hardware.execute(dict(request, action="load", **change))
            status.assert_not_called()

    def test_failed_save_retains_previous_preset(self):
        """Verify failed atomic replace during curve save leaves the prior preset and cleans temp files."""
        with tempfile.TemporaryDirectory() as directory, patch.dict(os.environ, XDG_STATE_HOME=directory):
            request = dict(self.curve(), action="save")
            path = Path(Hardware.execute(request)["savedPath"])
            original = path.read_text()
            with patch.object(Path, "replace", side_effect=OSError("disk full")), self.assertRaises(OSError):
                Hardware.execute(dict(request, enabled=True))
            self.assertEqual(path.read_text(), original)
            self.assertEqual(list(path.parent.iterdir()), [path])

    def test_transfer_rejects_bad_targets_and_invalid_drafts(self):
        """Verify save/copy/load reject path-traversal targets, invalid drafts, and unknown fans."""
        for request in [dict(self.curve(), action="save", profile="../bad"),
                        dict(self.curve(), action="copy", enabled=1),
                        {"action": "load", "profile": "Balanced", "fan": "other"}]:
            with patch.object(Hardware, "transfer_curve") as transfer, self.assertRaises(ValueError):
                Hardware.execute(request)
            transfer.assert_not_called()


if __name__ == "__main__":
    unittest.main()
