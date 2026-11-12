import json
from pathlib import Path
import tempfile
import unittest
from unittest import mock

import Lyrics
from Lyrics import choose, parse_lrc


class LyricsRobustnessTests(unittest.TestCase):
    def test_invalid_matching_duration_does_not_hide_valid_recording(self):
        good = {"trackName": "Song", "artistName": "Artist", "duration": 120, "syncedLyrics": "[00:02]Correct"}
        for duration in ("invalid", "NaN", "Infinity", [], {}, True, -10):
            with self.subTest(duration=duration):
                bad = {"trackName": "Song", "artistName": "Artist", "duration": duration, "syncedLyrics": "[00:01]Wrong"}
                self.assertEqual(choose([bad, good], "Song", "Artist", 120), [[2.0, "Correct"]])

    def test_negative_offset_and_invalid_seconds(self):
        self.assertEqual(parse_lrc("[offset:-1500]\n[00:01.00]Early\n[00:61]Invalid\n[00:03.00]Later"),
                         [[0, "Early"], [1.5, "Later"]])

    def test_lookup_caches_matches_and_refreshes_expired_or_corrupt_data(self):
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
        def response(url, payload):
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
