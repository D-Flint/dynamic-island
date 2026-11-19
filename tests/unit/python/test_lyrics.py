import unittest
from Lyrics import song_info, parse_lrc, choose

class LyricsTests(unittest.TestCase):
    def test_browser_title(self):
        self.assertEqual(song_info('Example Artist - Example Song (Official Music Video)', 'ExampleArtistVEVO'), ('Example Song', 'Example Artist'))
    def test_liner_descriptive_suffix(self):
        self.assertEqual(song_info('SIXTEEN TONS | Low Bass Singer Cover', 'Geoff Castellucci'), ('SIXTEEN TONS', 'Geoff Castellucci'))
        self.assertEqual(song_info('Artist - Song | Official Lyrics', 'Channel'), ('Song', 'Artist'))
        self.assertEqual(song_info('Song | Part Two', 'Artist'), ('Song | Part Two', 'Artist'))
    def test_timestamp_variants_and_instrumental_gap(self):
        self.assertEqual(parse_lrc('[00:01.20][00:04.500]Example line\n[00:03.00]\n[ar:Artist]'), [[1.2, 'Example line'], [3.0, ''], [4.5, 'Example line']])
    def test_only_matching_recording(self):
        base = dict(trackName='Example Song', artistName='Example Artist', duration=120, syncedLyrics='[00:01]Example line')
        self.assertEqual(choose([base], 'example song', 'example artist', 120), [[1.0, 'Example line']])
        self.assertEqual(choose([base], 'Other song', 'Example Artist', 120), [])
        self.assertEqual(choose([base], 'Example Song', 'Other Artist', 120), [])
        self.assertEqual(choose([base], 'Example Song', 'Example Artist', 160), [])
    def test_unsynced_is_not_guessed(self):
        self.assertEqual(choose([dict(trackName='Song', artistName='Artist', plainLyrics='Example line')], 'Song', 'Artist', 120), [])

if __name__ == '__main__': unittest.main()
