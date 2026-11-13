"""ASUS command isolation, input rejection and raw fan-curve preservation."""
from copy import deepcopy
import unittest
from unittest.mock import patch

import Hardware


def snapshot():
    return {"keyboard": "/xyz/ljones/aura/19b6_5_4", "effects": ["Static", "Breathe"],
            "effect": "Static", "rgb": [255, 0, 128], "rgb2": [0, 0, 0], "speed": "Med", "brightness": 2,
            "profiles": {"Balanced": {"CPU": {"enabled": False, "points": [
                {"temp": t, "pwm": p} for t, p in zip(
                    [30, 40, 50, 60, 70, 80, 90, 100], [12, 43, 48, 58, 68, 94, 114, 140])]}}}}


class HardwareTests(unittest.TestCase):
    def curve(self):
        return {"action": "curve", "profile": "Balanced", "fan": "CPU",
                "points": deepcopy(snapshot()["profiles"]["Balanced"]["CPU"]["points"]), "enabled": False}

    def rgb(self):
        return {"action": "rgb", "effect": "Static", "rgb": [255, 0, 128],
                "rgb2": [0, 0, 0], "speed": "Med", "brightness": 2}

    def test_rejects_malformed_requests_before_daemon_access(self):
        requests = [{"action": "unknown"}, self.curve(), self.curve(), self.curve(), self.curve(), self.rgb(), self.rgb()]
        requests[1]["points"].pop()
        requests[2]["points"][2]["temp"] = 20
        requests[3]["points"][2]["pwm"] = 0
        requests[4]["points"][2]["temp"] = 101
        requests[5]["rgb"] = [0, 256, 0]
        requests[6]["brightness"] = True
        for request in requests:
            with self.subTest(request=request), patch.object(Hardware, "status") as status:
                with self.assertRaises(ValueError):
                    Hardware.execute(request)
                status.assert_not_called()

    def test_accepts_duplicate_temperature_points_from_firmware(self):
        request = self.curve()
        request["points"][7]["temp"] = 90
        self.assertEqual(Hardware.validate_request(request), "curve")

    def test_rgb_targets_only_builtin_keyboard_and_never_fans(self):
        with patch.object(Hardware, "status", return_value=snapshot()), \
                patch.object(Hardware, "backup", return_value="saved") as backup, \
                patch.object(Hardware, "set_property") as write, patch.object(Hardware, "call") as fan_call:
            self.assertTrue(Hardware.execute(self.rgb())["ok"])
            self.assertEqual(write.call_args_list[0].args,
                             (snapshot()["keyboard"], "xyz.ljones.Aura", "LedModeData",
                              "(uu(yyy)(yyy)ss)", 0, 0, 255, 0, 128, 0, 0, 0, "Med", "Right"))
            self.assertEqual(write.call_args_list[1].args,
                             (snapshot()["keyboard"], "xyz.ljones.Aura", "Brightness", "u", 2))
            backup.assert_called_once()
            fan_call.assert_not_called()

    def test_curve_preserves_raw_pwm_and_selected_profile_fan(self):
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
        with patch.object(Hardware, "status", return_value=snapshot()), \
                patch.object(Hardware, "backup", return_value="saved"), patch.object(Hardware, "call") as write:
            Hardware.execute({"action": "firmware", "profile": "Balanced", "fan": "CPU"})
            write.assert_called_once_with("SetProfileFanCurveEnabled", "usb", 0, "CPU", "false")

    def test_unsupported_effect_and_fan_do_not_write(self):
        for request in [dict(self.rgb(), effect="Pulse"), dict(self.curve(), fan="GPU")]:
            with patch.object(Hardware, "status", return_value=snapshot()), \
                    patch.object(Hardware, "backup") as backup, self.assertRaises(ValueError):
                Hardware.execute(request)
            backup.assert_not_called()

    def test_backup_failure_prevents_writes(self):
        with patch.object(Hardware, "status", return_value=snapshot()), \
                patch.object(Hardware, "backup", side_effect=OSError("disk full")), \
                patch.object(Hardware, "call") as write, self.assertRaises(OSError):
            Hardware.execute(self.curve())
        write.assert_not_called()

    def test_acknowledged_but_unretained_write_is_not_reported_as_success(self):
        with patch.object(Hardware, "status", return_value=snapshot()), \
                patch.object(Hardware, "backup", return_value="saved"), \
                patch.object(Hardware, "call"), self.assertRaisesRegex(RuntimeError, "did not retain"):
            Hardware.execute(dict(self.curve(), enabled=True))

    def test_missing_or_ambiguous_keyboard_does_not_fall_back_to_other_aura(self):
        for output in ["/xyz/ljones/aura/193b_6_5", "/xyz/ljones/aura/19b6_1\n/xyz/ljones/aura/19b6_2"]:
            with patch.object(Hardware, "run", return_value=output), self.assertRaises(RuntimeError):
                Hardware.keyboard()


if __name__ == "__main__":
    unittest.main()
