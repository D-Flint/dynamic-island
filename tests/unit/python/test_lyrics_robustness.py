"""Tests Lyrics resilience against bad metadata durations, LRC offsets, stale/corrupt cache, and unsafe HTTP responses."""

import json
from pathlib import Path
import tempfile
import unittest
from unittest import mock

import Lyrics
from Lyrics import choose, parse_lrc


class LyricsRobustnessTests(unittest.TestCase):
    """Unit tests for Lyrics edge-case validation, cache expiry/recovery, and fetch safety checks."""

    def test_invalid_matching_duration_does_not_hide_valid_recording(self):
        """Verify non-finite, boolean, or negative candidate durations are skipped rather than shadowing valid rows."""
        good = {"trackName": "Song", "artistName": "Artist", "duration": 120, "syncedLyrics": "[00:02]Correct"}
        for duration in ("invalid", "NaN", "Infinity", [], {}, True, -10):
            with self.subTest(duration=duration):
                bad = {"trackName": "Song", "artistName": "Artist", "duration": duration, "syncedLyrics": "[00:01]Wrong"}
                self.assertEqual(choose([bad, good], "Song", "Artist", 120), [[2.0, "Correct"]])

    def test_negative_offset_and_invalid_seconds(self):
        """Verify negative LRC [offset:] clamps at 0s and out-of-range seconds are ignored."""
        self.assertEqual(parse_lrc("[offset:-1500]\n[00:01.00]Early\n[00:61]Invalid\n[00:03.00]Later"),
                         [[0, "Early"], [1.5, "Later"]])

    def test_lookup_caches_matches_and_refreshes_expired_or_corrupt_data(self):
        """Verify lookup() caches hits, refreshes after 30+ day TTL expiry, and recovers from corrupt cache JSON."""
        row = {"trackName": "Song", "artistName": "Artist", "duration": 120, "syncedLyrics": "[00:02]Correct"}
        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(Path, "home", return_value=Path(tmp)), \
                mock.patch.object(Lyrics.time, "time", return_value=10000000) as clock, \
                mock.patch.object(Lyrics, "fetch", return_value=[row]) as fetch:
            self.assertEqual(Lyrics.lookup("Song", "Artist", 120)["lines"], [[2.0, "Correct"]])
            self.assertEqual(Lyrics.lookup("Song", "Artist", 120)["status"], "ready")
            self.assertEqual(fetch.call_count, 1)
            clock.return_value += 31 * 86400
            self.assertEqual(Lyrics.lookup("Song", "Artist", 120)["status"], "ready")
            self.assertEqual(fetch.call_count, 2)
            cache = next((Path(tmp) / ".cache/omarchy/island-lyrics").glob("*.json"))
            cache.write_text("{invalid")
            self.assertEqual(Lyrics.lookup("Song", "Artist", 120)["status"], "ready")
            self.assertEqual(fetch.call_count, 3)

    def test_fetch_rejects_redirect_oversize_and_wrong_shape(self):
        """Verify fetch() rejects cross-host redirects, responses exceeding MAX_BYTES, and non-list JSON."""
        def response(url, payload):
            """Build a mock urllib response context manager returning url and payload."""
            result = mock.MagicMock()
            result.url = url
            result.read.return_value = payload
            result.__enter__.return_value = result
            return result

        cases = [("https://other.invalid/", b"[]"),
                 ("https://lrclib.net/", b"x" * (Lyrics.MAX_BYTES + 1)),
                 ("https://lrclib.net/", json.dumps({"bad": True}).encode())]
        for url, payload in cases:
            with self.subTest(url=url, size=len(payload)), \
                    mock.patch.object(Lyrics.urllib.request, "urlopen", return_value=response(url, payload)):
                with self.assertRaises(ValueError):
                    Lyrics.fetch({"track_name": "Song"})


if __name__ == "__main__":
    unittest.main()
