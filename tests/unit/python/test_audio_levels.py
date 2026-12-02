"""Tests AudioLevels PCM spectrum analysis, band mapping, and monitor subprocess cleanup."""
import contextlib
import io
import json
import math
import struct
import unittest
from unittest import mock

import AudioLevels


class AudioLevelsTests(unittest.TestCase):
    """Unit tests for AudioLevels.main() using mocked PipeWire/PulseAudio subprocesses."""

    def run_frames(self, data):
        """Feed synthetic PCM bytes to AudioLevels.main() and verify monitor setup and cleanup."""
        process = mock.Mock()
        process.stdout = io.BytesIO(data)
        output = io.StringIO()
        with mock.patch.object(AudioLevels.subprocess, "check_output", return_value="test-sink\n"), \
             mock.patch.object(AudioLevels.subprocess, "Popen", return_value=process) as spawn, \
             mock.patch.object(AudioLevels.signal, "signal"), contextlib.redirect_stdout(output):
            AudioLevels.main()
        process.terminate.assert_called_once()
        process.wait.assert_called_once()
        self.assertIn("--device=test-sink.monitor", spawn.call_args.args[0])
        return [json.loads(line) for line in output.getvalue().splitlines()]

    def test_silence_and_incomplete_frame(self):
        """Verify zeroed PCM emits a single all-zero band row and drops trailing partial frames."""
        rows = self.run_frames(bytes(1024) + b"\0" * 100)
        self.assertEqual(rows, [[0, 0, 0, 0, 0]])

    def test_tone_activates_matching_band(self):
        """Verify a 500 Hz sine wave peaks in the expected frequency band with normalized [0, 1] levels."""
        samples = [round(10000 * math.sin(2 * math.pi * 500 * n / 8000)) for n in range(512)]
        rows = self.run_frames(struct.pack("<512h", *samples))
        self.assertEqual(len(rows), 1)
        self.assertEqual(len(rows[0]), 5)
        self.assertEqual(rows[0].index(max(rows[0])), 2)
        self.assertTrue(all(0 <= value <= 1 for value in rows[0]))

    def test_no_default_sink_does_not_start_monitor(self):
        """Verify AudioLevels exits cleanly without spawning parec when no default sink exists."""
        with mock.patch.object(AudioLevels.subprocess, "check_output", return_value="\n"), \
             mock.patch.object(AudioLevels.subprocess, "Popen") as spawn:
            AudioLevels.main()
        spawn.assert_not_called()


if __name__ == "__main__":
    unittest.main()
