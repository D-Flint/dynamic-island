import json
import os
from pathlib import Path
import socketserver
import subprocess
import sys
import tempfile
import threading
import unittest
from unittest.mock import patch

import EasyEffectsPresets as presets


class EasyEffectsPresetsTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="ee-test-")
        self.addCleanup(temporary.cleanup)
        directory = Path(temporary.name)
        env = patch.dict(os.environ, XDG_DATA_HOME=str(directory / "data"), XDG_RUNTIME_DIR=str(directory))
        self.addCleanup(env.stop)
        env.start()
        self.names = {"input": "Clear Bass <b>", "output": "Warm"}
        self.commands = []
        for pipeline in self.names:
            (directory / "data" / "easyeffects" / pipeline).mkdir(parents=True)
        self.output = directory / "data/easyeffects/output"

    def save(self, name, pipeline="output"):
        (self.output.parent / pipeline / f"{name}.json").write_text("{}")

    def serve(self, *, load=True, reply=True, delay=0):
        fixture = self

        class Handler(socketserver.StreamRequestHandler):
            def handle(self):
                # Record the addressed pipeline and answer as the 8.3 socket does.
                for line in self.rfile:
                    parts = line.decode().removesuffix("\n").split(":", 2)
                    fixture.commands.append(parts)
                    action, pipeline = parts[:2]
                    if action == "load_preset" and load:
                        fixture.names[pipeline] = parts[2]
                    elif action == "get_last_loaded_preset":
                        if reply:
                            self.wfile.write((fixture.names[pipeline] + "\n").encode())
                        else:
                            threading.Event().wait(0.15)
                        return

        # Bind after a delay when simulating a cold app launch.
        server = socketserver.UnixStreamServer(str(presets.socket_path()), Handler, bind_and_activate=False)
        errors = []

        def run():
            if delay:
                threading.Event().wait(delay)
            try:
                server.server_bind()
                server.server_activate()
            except OSError as error:
                errors.append(error)
                return
            server.serve_forever(poll_interval=0.01)

        if not delay:
            server.server_bind()
            server.server_activate()
            thread = threading.Thread(target=server.serve_forever, kwargs={"poll_interval": 0.01}, daemon=True)
        else:
            thread = threading.Thread(target=run, daemon=True)
        thread.start()

        def cleanup():
            if thread.is_alive():
                server.shutdown()
            thread.join()
            server.server_close()
            self.assertFalse(errors)

        self.addCleanup(cleanup)

    def test_status_discovers_sorted_output_names_and_does_not_start_app(self):
        for name in ("Warm", "bass", "Clear Bass <b>", "No\nLine", "é" * 51):
            self.save(name)
        self.save("Input only", "input")
        (self.output / "Directory.json").mkdir()
        (self.output / "Unrelated.txt").touch()
        with patch.object(presets.shutil, "which", return_value="/bin/easyeffects"), patch.object(presets.subprocess, "Popen") as launch:
            self.assertEqual(presets.status(), {"presets": ["bass", "Clear Bass <b>", "Warm"], "active": ""})
            launch.assert_not_called()

    def test_xdg_data_falls_back_to_home_for_relative_value(self):
        with patch.dict(os.environ, XDG_DATA_HOME="relative"):
            self.assertEqual(presets.output_directory(), Path.home() / ".local/share/easyeffects/output")

    def test_status_and_apply_use_output_even_when_names_overlap(self):
        name = "Clear Bass <b>"
        self.save(name)
        self.save(name, "input")
        self.serve()
        self.assertEqual(presets.status(), {"presets": [name], "active": "Warm"})
        self.assertEqual(presets.apply(name), {"active": name})
        self.assertEqual(self.commands, [["get_last_loaded_preset", "output"],
                                        ["load_preset", "output", name], ["get_last_loaded_preset", "output"]])

    def test_cli_passes_option_like_names_literally(self):
        name = "-Live <b>"
        self.save(name)
        self.serve()
        output = subprocess.check_output([sys.executable, presets.__file__, "apply", "--", name], text=True)
        self.assertEqual(json.loads(output), {"active": name})

    def test_apply_starts_hidden_and_waits_for_socket(self):
        self.save("Clear Bass")
        with patch.object(presets.shutil, "which", return_value="/bin/easyeffects"), patch.object(
            presets.subprocess, "Popen", side_effect=lambda *args, **kwargs: self.serve(delay=0.12)
        ) as launch:
            self.assertEqual(presets.apply("Clear Bass"), {"active": "Clear Bass"})
        launch.assert_called_once_with(["/bin/easyeffects", "--service-mode"], stdin=subprocess.DEVNULL,
                                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)

    def test_apply_reports_mismatched_readback(self):
        self.save("Clear Bass")
        self.serve(load=False)
        self.assertEqual(presets.apply("Clear Bass"), {"active": "Warm", "error": "applyFailed"})

    def test_apply_reports_readback_timeout_without_confirming_selection(self):
        self.save("Clear Bass")
        self.serve(reply=False)
        with patch.object(presets, "SOCKET_TIMEOUT", 0.05):
            self.assertEqual(presets.apply("Clear Bass"), {"error": "timeout"})

    def test_apply_rejects_input_only_and_line_break_names_without_connecting(self):
        self.save("Input only", "input")
        self.save("No\nLine")
        with patch.object(presets, "connect") as connect:
            self.assertEqual(presets.apply("Input only"), {"error": "applyFailed"})
            self.assertEqual(presets.apply("No\nLine"), {"error": "applyFailed"})
            connect.assert_not_called()

    def test_missing_application_and_empty_directory(self):
        with patch.object(presets.shutil, "which", return_value=None):
            self.assertEqual(presets.status(), {"presets": [], "active": "", "error": "missing"})
            self.save("Warm")
            self.assertEqual(presets.apply("Warm"), {"error": "missing"})
