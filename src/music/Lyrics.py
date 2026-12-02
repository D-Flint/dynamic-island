"""Bounded, cached LRCLIB lookup; stdout is one JSON object for the QML host."""
import hashlib
import json
import math
import re
import sys
import time
import unicodedata
import urllib.parse
import urllib.request
from pathlib import Path

# Cap API response reads and LRC text slicing at 512 KB to bound memory and disk usage.
MAX_BYTES = 512_000


def normalize(value):
    """Normalize track or artist strings with NFKC and casefolding for tolerant matching."""
    value = unicodedata.normalize('NFKC', str(value))
    return re.sub(r'[^\w]+', ' ', value.casefold()).strip()


def song_info(title, artist):
    """Strip common video/channel tags and extract clean (title, artist) strings for search."""
    title = re.sub(r'\s*[\[(](?:official|lyric|music video|audio|visualizer)[^\])]*[\])]', '', title, flags=re.I).strip()
    # Liner can append a video description after a pipe, rather than a track name.
    parts = re.split(r'\s+\|\s+', title, maxsplit=1)
    if len(parts) == 2 and re.search(r'\b(?:cover|lyrics?|official|video|audio|visuali[sz]er)\b', parts[1], re.I):
        title = parts[0].strip()
    # Browser players often put the artist in the title and channel in artist.
    match = re.match(r'^(.+?)\s+[–—-]\s+(.+)$', title)
    if match:
        artist, title = match.groups()
    artist = re.sub(r'(?:VEVO| - Topic)$', '', artist, flags=re.I).strip()
    return title[:300], artist[:200]


def parse_lrc(raw):
    """Parse timestamped LRC lines into sorted [seconds, text] pairs, applying any [offset:ms] tag."""
    entries = []
    offset = re.search(r'\[offset:([+-]?\d+)\]', raw, re.I)
    shift = int(offset.group(1)) / 1000 if offset else 0
    for line in raw.splitlines()[:3000]:
        marks = re.findall(r'\[(\d{1,3}):(\d{2}(?:\.\d{1,3})?)\]', line)
        text = re.sub(r'\[[^]]*\]', '', line).strip()[:500]
        for minute, second in marks:
            if float(second) < 60:
                entries.append([max(0, int(minute) * 60 + float(second) + shift), text])
    return sorted(entries, key=lambda row: row[0])[:2000]


def fetch(params):
    """Query the LRCLIB search API with strict host, size, and timeout bounds."""
    url = 'https://lrclib.net/api/search?' + urllib.parse.urlencode(params)
    request = urllib.request.Request(url, headers={'User-Agent': 'OmarchyDynamicIsland/1.0 (desktop synced lyrics)', 'Accept': 'application/json'})
    with urllib.request.urlopen(request, timeout=8) as response:
        if urllib.parse.urlparse(response.url).hostname != 'lrclib.net':
            raise ValueError('unexpected redirect')
        raw = response.read(MAX_BYTES + 1)
        if len(raw) > MAX_BYTES:
            raise ValueError('response too large')
    rows = json.loads(raw)
    if not isinstance(rows, list):
        raise ValueError('invalid response')
    return rows[:100]


def choose(rows, title, artist, duration):
    """Pick the closest-duration synced lyrics matching normalized title and artist."""
    matches = []
    for row in rows:
        if not isinstance(row, dict) or not isinstance(row.get('syncedLyrics'), str):
            continue
        if normalize(row.get('trackName', '')) != normalize(title):
            continue
        if normalize(row.get('artistName', '')) != normalize(artist):
            continue
        if duration > 0:
            raw_duration = row.get('duration')
            if isinstance(raw_duration, bool):
                continue
            try:
                candidate_duration = float(raw_duration)
            except (TypeError, ValueError, OverflowError):
                continue
            if not math.isfinite(candidate_duration) or candidate_duration < 0:
                continue
            difference = abs(candidate_duration - duration)
        else:
            difference = 0
        # Avoid silently showing a different recording/version's timestamps.
        if duration > 0 and difference > 5:
            continue
        lines = parse_lrc(row['syncedLyrics'][:MAX_BYTES])
        if lines:
            matches.append((difference, lines))
    return min(matches, key=lambda item: item[0])[1] if matches else []


def lookup(title, artist, duration):
    """Return cached or freshly fetched synced lyrics, caching hits for 30 days and misses for 1 hour."""
    title, artist = song_info(title, artist)
    if not title or not artist:
        return {'status': 'unavailable', 'lines': []}
    identity = json.dumps([title, artist, round(duration)], ensure_ascii=False)
    cache = Path.home() / '.cache/omarchy/island-lyrics'
    path = cache / (hashlib.sha256(identity.encode()).hexdigest() + '.json')
    try:
        cached = json.loads(path.read_text())
        if time.time() - cached['saved'] < (86400 * 30 if cached['lines'] else 3600):
            return {'status': 'ready' if cached['lines'] else 'unavailable', 'lines': cached['lines']}
    except (OSError, ValueError, KeyError, TypeError):
        pass
    lines = choose(fetch(dict(track_name=title, artist_name=artist)), title, artist, duration)
    try:
        cache.mkdir(parents=True, exist_ok=True)
        temporary = path.with_suffix('.tmp')
        temporary.write_text(json.dumps(dict(saved=time.time(), lines=lines)))
        temporary.replace(path)
    except OSError:
        pass
    return {'status': 'ready' if lines else 'unavailable', 'lines': lines}


# Parse the JSON query argument from QML and emit a single JSON payload on stdout.
if __name__ == '__main__':
    key = sys.argv[1] if len(sys.argv) > 1 else ''
    try:
        data = json.loads(key)
        result = lookup(str(data['title'])[:500], str(data['artist'])[:300], max(0, min(86400, float(data.get('duration', 0)))))
    except Exception:
        result = {'status': 'unavailable', 'lines': []}
    print(json.dumps(dict(key=key, **result)), flush=True)
