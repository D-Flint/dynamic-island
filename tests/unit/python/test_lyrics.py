"""Tests Lyrics title/artist extraction, LRC timestamp parsing, and strict synced-lyric matching."""

import unittest
from Lyrics import song_info, parse_lrc, choose

class LyricsTests(unittest.TestCase):
    """Unit tests for Lyrics.song_info(), parse_lrc(), and choose()."""

    def test_browser_title(self):
        """Verify Artist - Song titles strip promotional suffixes and VEVO channel tags."""
        self.assertEqual(song_info('Example Artist - Example Song (Official Music Video)', 'ExampleArtistVEVO'), ('Example Song', 'Example Artist'))
    def test_liner_descriptive_suffix(self):
        """Verify descriptive pipe suffixes strip cleanly without discarding real song subtitles."""
        self.assertEqual(song_info('SIXTEEN TONS | Low Bass Singer Cover', 'Geoff Castellucci'), ('SIXTEEN TONS', 'Geoff Castellucci'))
        self.assertEqual(song_info('Artist - Song | Official Lyrics', 'Channel'), ('Song', 'Artist'))
        self.assertEqual(song_info('Song | Part Two', 'Artist'), ('Song | Part Two', 'Artist'))
    def test_timestamp_variants_and_instrumental_gap(self):
        """Verify multi-tag LRC lines expand in order, blank tags mark gaps, and metadata tags drop."""
        self.assertEqual(parse_lrc('[00:01.20][00:04.500]Example line\n[00:03.00]\n[ar:Artist]'), [[1.2, 'Example line'], [3.0, ''], [4.5, 'Example line']])
    def test_only_matching_recording(self):
        """Verify choose() matches case-insensitively while rejecting mismatched track, artist, or duration."""
        base = dict(trackName='Example Song', artistName='Example Artist', duration=120, syncedLyrics='[00:01]Example line')
        self.assertEqual(choose([base], 'example song', 'example artist', 120), [[1.0, 'Example line']])
        self.assertEqual(choose([base], 'Other song', 'Example Artist', 120), [])
        self.assertEqual(choose([base], 'Example Song', 'Other Artist', 120), [])
        self.assertEqual(choose([base], 'Example Song', 'Example Artist', 160), [])
    def test_unsynced_is_not_guessed(self):
        """Verify plainLyrics without synced timestamps never produce fabricated timed lyrics."""
        self.assertEqual(choose([dict(trackName='Song', artistName='Artist', plainLyrics='Example line')], 'Song', 'Artist', 120), [])

if __name__ == '__main__': unittest.main()
