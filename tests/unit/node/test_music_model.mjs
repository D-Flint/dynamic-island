// Verifies MusicModel.js timed lyric lookup (300 ms lead time, instrumental gaps,
// backward seeks), compact lyric/title fallback text, and bounded seek position math.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

// Load MusicModel.js into an isolated VM context matching QML library execution.
const music = vm.createContext({});
vm.runInContext(readFileSync(new URL("../../../src/music/MusicModel.js", import.meta.url), "utf8"), music);
// Verify lyricAt 300 ms lead time, instrumental gap handling, backward seeks, and invalid positions.
const lines = [[1, "First"], [3, ""], [5, "Second"], [9, "Third"]];
assert.equal(music.lyricAt(lines, 0).index, -1, "instrumental intro has no current lyric");
assert.equal(music.lyricAt(lines, 0.69).index, -1, "line remains hidden before the lead time");
assert.equal(music.lyricAt(lines, 0.70).text, "First", "line appears 300 ms before its timestamp");
assert.equal(music.lyricAt(lines, 2.70).text, "", "instrumental gaps also begin 300 ms early");
assert.equal(music.lyricAt(lines, 4.70).text, "Second", "later lines use the same lead time");
assert.equal(music.lyricAt(lines, 1).text, "First");
assert.equal(music.lyricAt(lines, 4).text, "", "instrumental gap stays empty");
assert.equal(music.lyricAt(lines, 4).index, 1, "neighbors remain tied to timestamps");
assert.equal(music.lyricAt(lines, 8).text, "Second");
assert.equal(music.lyricAt(lines, 2).text, "First", "backward seeks reset the current line");
assert.equal(music.lyricAt(lines, 20).text, "Third");
assert.equal(music.lyricAt([], 20).index, -1);
for (const position of [-1, NaN, Infinity, "3"]) assert.equal(music.lyricAt(lines, position).index, -1);
// Verify compactMediaText/compactLyric fallback behavior across intros, gaps, and blank lines.
assert.equal(music.compactMediaText("Track title", music.lyricAt(lines, 1).text), "First");
assert.equal(music.compactMediaText("Track title", music.lyricAt(lines, 4).text), "Track title", "instrumental gaps fall back to title");
assert.equal(music.compactLyric(lines, music.lyricAt(lines, 4).index), "First", "compact display retains the previous lyric in gaps");
assert.equal(music.compactLyric(lines, music.lyricAt(lines, 0).index), "", "intro has no previous lyric");
assert.equal(music.compactLyric(lines, music.lyricAt(lines, 5).index), "Second", "new lyrics replace the previous line");
assert.equal(music.compactLyric([[0, ""], [1, " "]], 1), "", "empty lyrics have no previous line");
assert.equal(music.compactMediaText("Track title", music.lyricAt(lines, 0).text), "Track title", "intro and missing lyrics fall back to title");
assert.equal(music.compactMediaText("Track title", "   "), "Track title");
assert.equal(music.compactMediaText("", "Current lyric"), "Current lyric");
// Verify seekPosition fraction clamping and rejection of non-positive or non-finite inputs.
assert.equal(music.seekPosition(0.5, 180), 90);
assert.equal(music.seekPosition(-0.1, 180), 0);
assert.equal(music.seekPosition(1.1, 180), 180);
for (const length of [0, -1, NaN, Infinity, "180"]) assert.equal(music.seekPosition(0.5, length), null);
for (const fraction of [NaN, Infinity, "0.5"]) assert.equal(music.seekPosition(fraction, 180), null);
console.log("PASS: timed lyrics, gaps, backward seeks, missing timing, bounded seek positions");
