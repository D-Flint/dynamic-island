// Qt Quick test suite for MusicView transport controls, seek scrubbing, playback wave, timed lyrics, and layout.
import QtQuick
import QtTest
import Quickshell.Services.Mpris
import qs.Commons
import "../.." as Island

TestCase {
  id: test
  name: "MusicView"
  width: 500; height: 500
  when: windowShown
  visible: true

  // Mock MPRIS player, preferences, and hub stubs driving MusicView without an external media session.
  QtObject {
    id: fakePlayer
    property string uniqueId: "synthetic-track"
    property string trackTitle: "A deliberately long synthetic track title for testing truncation and wrapping"
    property string trackArtist: "Synthetic artist"
    property string trackArtUrl: ""
    property real position: 30
    property bool canSeek: true
    property bool positionSupported: true
    property bool canControl: true
    property bool canGoPrevious: true
    property bool canGoNext: true
    property bool canTogglePlaying: true
    property bool shuffleSupported: true
    property bool shuffle: false
    property bool loopSupported: true
    property int loopState: MprisLoopState.None
    property int toggles: 0
    property int previousCalls: 0
    property int nextCalls: 0
    function seek(offset) { position += offset }
    function togglePlaying() { toggles++ }
    function previous() { previousCalls++ }
    function next() { nextCalls++ }
  }
  QtObject {
    id: fakePreferences
    property bool lyricsVisible: true
    function setLyricsVisible(value) {
      lyricsVisible = !!value
      hub.saves++
      return true
    }
  }
  QtObject {
    id: hub
    property var preferences: fakePreferences
    property var player: test.hasPlayer ? fakePlayer : null
    property bool hasMedia: test.hasPlayer
    property bool playing: true
    property bool motionEnabled: true
    property bool hasMediaProgress: mediaLength > 0 && mediaPosition >= 0
    property real mediaLength: 180
    property real reportedPosition: -1
    property real mediaPosition: hub.player && hub.player.positionSupported ? (reportedPosition >= 0 ? reportedPosition : hub.player.position) : -1
    property int saves: 0
    property int lyricIndex: 1
    property var lyricLines: [[1, "Before this synthetic lyric"], [2, "Current synthetic lyric"], [3, "Next synthetic lyric"], [4, "Second upcoming lyric"]]
    property string lyricLine: "Current synthetic lyric"
    property string lyricStatus: "ready"
    property color accent: "#6EE7B7"
    property color ink: "#FFFFFF"
    property color mutedInk: "#A1A1AA"
    function tr(key) { return key === "playbackPosition" ? "%1 of %2" : key }
    function formatTime(seconds) { return String(seconds) }
  }
  property bool hasPlayer: true
  // Host backdrop container and MusicView instance under test.
  Rectangle {
    id: scene
    width: 450; height: view.implicitHeight + 32
    color: "#08090B"
    Island.MusicView { id: view; hub: hub; width: 418; x: 16; y: 16 }
  }
  // Lookup helper and per-test reset restoring default player, lyric, and motion state.
  function button(name) { return findChild(view, name) }
  function init() {
    hasPlayer = true
    view.width = 418
    fakePlayer.uniqueId = "synthetic-track"
    fakePlayer.position = 30; fakePlayer.toggles = 0; fakePlayer.previousCalls = 0; fakePlayer.nextCalls = 0
    fakePlayer.shuffle = false; fakePlayer.shuffleSupported = true
    fakePlayer.loopState = MprisLoopState.None; fakePlayer.loopSupported = true
    fakePlayer.canSeek = true; fakePlayer.positionSupported = true; fakePreferences.lyricsVisible = true; hub.saves = 0
    hub.mediaLength = 180
    hub.reportedPosition = -1
    hub.lyricIndex = 1; hub.playing = true; hub.motionEnabled = true; Style.reducedMotion = false
    hub.lyricStatus = "ready"; hub.lyricLine = "Current synthetic lyric"
    mouseMove(scene, 4, 4)
    wait(0)
  }
  // Verify hover/active borders, primary button transparency, and shuffle/repeat mode cycling.
  function test_transport_and_modes() {
    const playPause = button("playPause")
    const previous = button("previous")
    // Secondary transport actions get a border only during interaction.
    compare(previous.color.a, 0)
    compare(previous.border.width, 0)
    mouseMove(previous)
    tryVerify(() => previous.border.width === 1)
    compare(previous.color.a, 0)

    // A primary action keeps its transparent background even when hovered.
    compare(playPause.color.a, 0)
    compare(playPause.border.width, 1)
    compare(playPause.border.color, playPause.accent)
    mouseMove(playPause)
    tryVerify(() => previous.border.width === 0)
    compare(playPause.color.a, 0)
    mouseClick(playPause); compare(fakePlayer.toggles, 1)
    mouseClick(button("previous")); compare(fakePlayer.previousCalls, 1)
    mouseClick(button("next")); compare(fakePlayer.nextCalls, 1)
    mouseClick(button("shuffle")); compare(fakePlayer.shuffle, true)
    mouseClick(button("repeat")); compare(fakePlayer.loopState, MprisLoopState.Playlist)
    mouseClick(button("repeat")); compare(fakePlayer.loopState, MprisLoopState.Track)
    mouseClick(button("repeat")); compare(fakePlayer.loopState, MprisLoopState.None)
  }
  // Verify player capability flags and disconnect state disable or hide unsupported controls.
  function test_capability_and_disconnect() {
    fakePlayer.shuffleSupported = false; fakePlayer.loopSupported = false; fakePlayer.canSeek = false
    compare(button("shuffle").visible, false); compare(button("repeat").visible, false)
    compare(button("seek").enabled, false)
    compare(button("rewind10").enabled, false); compare(button("forward10").enabled, false)
    hasPlayer = false
    compare(button("playPause").enabled, false)
    compare(button("previous").enabled, false); compare(button("next").enabled, false)
    compare(button("rewind10").enabled, false); compare(button("forward10").enabled, false)
    compare(fakePlayer.toggles, 0)
  }
  // Verify 10-second rewind/forward jumps clamp to track bounds, preview while lagging, and disable when unsupported.
  function test_ten_second_jumps() {
    const rewind = button("rewind10")
    const forward = button("forward10")
    const slider = button("seek")
    compare(rewind.Accessible.name, "rewind10")
    compare(forward.Accessible.name, "forward10")

    // Simulate the player's reported position lagging behind two quick jumps.
    hub.reportedPosition = 30
    mouseClick(forward); compare(fakePlayer.position, 40)
    forward.forceActiveFocus()
    keyClick(Qt.Key_Space); compare(fakePlayer.position, 50)
    compare(slider.previewPosition, 50)
    hub.reportedPosition = -1
    compare(slider.previewPosition, -1)
    rewind.Accessible.pressAction(); compare(fakePlayer.position, 40)

    fakePlayer.position = 5
    mouseClick(rewind); compare(fakePlayer.position, 0)
    fakePlayer.position = 175
    mouseClick(forward); compare(fakePlayer.position, 180)
    compare(fakePlayer.nextCalls, 0)

    fakePlayer.positionSupported = false
    compare(rewind.enabled, false); compare(forward.enabled, false)
    fakePlayer.positionSupported = true
    hub.mediaLength = -1
    compare(rewind.enabled, false); compare(forward.enabled, false)
  }
  // Verify clicking the seek bar jumps to the clicked position and Left/Right keys step by 5 seconds.
  function test_pointer_and_keyboard_seek() {
    var slider = button("seek")
    mouseClick(slider, slider.width / 2, slider.height / 2)
    compare(fakePlayer.position, 90)
    slider.forceActiveFocus()
    keyClick(Qt.Key_Right); compare(fakePlayer.position, 95)
    keyClick(Qt.Key_Left); compare(fakePlayer.position, 90)
  }
  // Verify pointer scrubbing tracks preview position without committing until release.
  function test_pointer_scrub() {
    var slider = button("seek")
    var thumb = button("seekThumb")
    var y = slider.height / 2
    hub.reportedPosition = 30

    mousePress(slider, 70, y)
    verify(view.scrubbing)
    mouseMove(slider, 268, y)
    compare(thumb.x + thumb.width / 2, 268)
    compare(fakePlayer.position, 30)
    mouseMove(slider, slider.width + 8, y)
    compare(slider.displayedFraction, 1)
    tryCompare(thumb, "opacity", 1)
    mouseMove(slider, 130, y + slider.height)
    compare(thumb.x + thumb.width / 2, 130)
    mouseRelease(slider, 130, y + slider.height)
    verify(!view.scrubbing)
    compare(fakePlayer.position, 130 / slider.width * hub.mediaLength)
    compare(hub.mediaPosition, 30)
    compare(thumb.x + thumb.width / 2, 130)
    hub.reportedPosition = -1
    compare(slider.previewPosition, -1)
    compare(thumb.x + thumb.width / 2, 130)
  }
  // Verify changing tracks mid-scrub cancels the gesture without seeking the new track.
  function test_scrub_cancels_on_track_change() {
    var slider = button("seek")
    Style.reducedMotion = true
    mousePress(slider, 70, slider.height / 2)
    mouseMove(slider, 200, slider.height / 2)
    compare(slider.displayedFraction, 200 / slider.width)
    fakePlayer.uniqueId = "another-track"
    mouseMove(slider, 250, slider.height / 2)
    verify(!view.scrubbing)
    compare(slider.displayedFraction, 30 / 180)
    mouseRelease(slider, 250, slider.height / 2)
    compare(fakePlayer.position, 30)
  }
  // Verify seek bar hover reveals the thumb and thickens the track unless seeking is disabled.
  function test_seek_hover() {
    var slider = button("seek")
    var trackScale = button("seekTrack").transform[0]
    var thumb = button("seekThumb")
    compare(thumb.opacity, 0)
    mouseMove(slider, slider.width / 2, slider.height / 2)
    compare(thumb.opacity, 0)
    tryCompare(thumb, "opacity", 1)
    compare(trackScale.yScale, 1.4)
    compare(fakePlayer.position, 30)
    mouseMove(scene, 4, 4)
    tryCompare(thumb, "opacity", 0)
    compare(trackScale.yScale, 1)

    hub.motionEnabled = false
    mouseMove(slider, slider.width / 2, slider.height / 2)
    compare(thumb.opacity, 1)
    fakePlayer.canSeek = false
    compare(thumb.opacity, 0)
    compare(trackScale.yScale, 1)
  }
  // Verify playback progress smoothing vs immediate snapping on track changes, pause, or reduced motion.
  function test_playback_progress() {
    var slider = button("seek")
    compare(slider.shownFraction, 30 / 180)
    fakePlayer.position = 30.05
    compare(slider.shownFraction, 30 / 180)
    tryCompare(slider, "shownFraction", 30.05 / 180)

    fakePlayer.position = 30.1
    fakePlayer.uniqueId = "next-track"
    compare(slider.shownFraction, 30.1 / 180)
    fakePlayer.position = 95
    compare(slider.shownFraction, 95 / 180)
    fakePlayer.position = 3
    compare(slider.shownFraction, 3 / 180)

    fakePlayer.position = 3.05
    hub.playing = false
    compare(slider.shownFraction, 3.05 / 180)
    fakePlayer.position = 3.1
    compare(slider.shownFraction, 3.1 / 180)
    hub.playing = true
    fakePlayer.position = 3.15
    hub.motionEnabled = false
    compare(slider.shownFraction, 3.15 / 180)
    hub.motionEnabled = true
    fakePlayer.position = 3.2
    Style.reducedMotion = true
    compare(slider.shownFraction, 3.2 / 180)
  }
  // Verify playback wave animates only while playing, visible, non-scrubbing, and motion is enabled.
  function test_playback_wave() {
    const slider = button("seek")
    const wave = button("seekWave")
    const phase = wave.phase
    tryVerify(() => wave.visible && wave.phase !== phase)
    compare(slider.displayedFraction, 30 / 180)

    hub.playing = false
    const pausedPhase = wave.phase
    tryCompare(wave, "visible", false)
    compare(wave.phase, pausedPhase)
    hub.playing = true
    tryVerify(() => wave.visible && wave.phase !== pausedPhase)

    hub.reportedPosition = 30
    mousePress(slider, 200, slider.height / 2)
    verify(!slider.waveActive)
    mouseRelease(slider, 200, slider.height / 2)
    verify(!slider.waveActive)
    hub.reportedPosition = -1
    verify(slider.waveActive)

    hub.motionEnabled = false
    compare(wave.visible, false)
    hub.motionEnabled = true
    tryCompare(wave, "visible", true)
    Style.reducedMotion = true
    compare(wave.visible, false)
    Style.reducedMotion = false
    tryCompare(wave, "visible", true)

    view.visible = false
    verify(!slider.waveActive)
    view.visible = true
    fakePlayer.position = 0
    compare(wave.visible, false)
    fakePlayer.position = hub.mediaLength
    tryCompare(wave, "visible", true)
    compare(slider.displayedFraction, 1)
  }
  // Verify lyrics toggle persists preference and unavailable/untimed lyric states display fallback labels.
  function test_lyrics_visibility_and_unavailable() {
    mouseClick(button("lyricsToggle")); compare(fakePreferences.lyricsVisible, false); compare(hub.saves, 1)
    button("lyricsToggle").forceActiveFocus()
    keyClick(Qt.Key_Space); compare(fakePreferences.lyricsVisible, true); compare(hub.saves, 2)
    hub.lyricStatus = "unavailable"; hub.lyricLine = ""
    compare(button("currentLyric").text, "lyricsUnavailable")
    hub.lyricStatus = "ready"; fakePlayer.positionSupported = false
    compare(button("currentLyric").text, "lyricsTimingUnavailable")
    compare(button("currentLyric").visible, true)
  }
  // Verify Accessible descriptions, range actions, and checkable toggle states on music controls.
  function test_accessibility() {
    compare(button("seek").Accessible.description, "30 of 180")
    button("seek").Accessible.increaseAction(); compare(fakePlayer.position, 35)
    button("seek").Accessible.decreaseAction(); compare(fakePlayer.position, 30)
    verify(button("shuffle").Accessible.checkable)
    button("shuffle").Accessible.pressAction(); verify(button("shuffle").Accessible.checked)
    verify(button("lyricsToggle").Accessible.checked)
  }
  // Verify timed lyrics list scrolls active lines to the top and honors instant motion overrides.
  function test_timed_lyric_scroll() {
    var list = button("timedLyrics")
    compare(list.currentIndex, 1)
    // Check what is visible in the viewport, including space for both upcoming rows.
    tryVerify(() => Math.abs(list.currentItem.mapToItem(list, 0, 0).y) < 1)
    tryVerify(() => list.itemAtIndex(3) && Math.abs(list.itemAtIndex(3).mapToItem(list, 0, 24).y - list.height) < 1)
    hub.lyricIndex = 2; wait(250)
    compare(list.currentIndex, 2)
    var forward = list.contentY
    hub.lyricIndex = 0; wait(250)
    compare(list.currentIndex, 0)
    verify(list.contentY < forward, "Backward seek must scroll back to its timed line")
    hub.lyricIndex = 2
    hub.motionEnabled = false
    compare(list.highlightMoveDuration, 0)
    compare(list.contentY, forward)
    hub.lyricIndex = 0; wait(0)
    verify(list.contentY < forward, "Island reduced motion must settle the active line immediately")
    hub.motionEnabled = true
    compare(list.highlightMoveDuration, 180)
    Style.reducedMotion = true
    compare(list.highlightMoveDuration, 0)
  }
  // Verify long timed lyrics wrap without truncation and resize list height cleanly across widths.
  function test_timed_lyric_wraps() {
    const list = button("timedLyrics")
    const original = hub.lyricLines
    const longLine = "This synthetic lyric needs more than one row to show every word at the expanded player's full size"
    try {
      hub.lyricIndex = -1
      hub.lyricLines = [[1, "Previous lyric"], [2, longLine], [3, "Next lyric"], [4, "Second upcoming lyric"]]
      hub.lyricIndex = 1
      tryVerify(() => list.currentItem && list.currentItem.text === longLine)
      const active = list.currentItem
      compare(active.font.pixelSize, 16)
      compare(list.itemAtIndex(2).font.pixelSize, 14)
      compare(list.itemAtIndex(3).font.pixelSize, 12)
      tryVerify(() => active.lineCount > 1)
      verify(!active.truncated)
      verify(active.height >= active.contentHeight)
      compare(list.height, 48 + active.height)
      tryVerify(() => list.itemAtIndex(2)?.height === 24)
      tryVerify(() => Math.abs(active.mapToItem(list, 0, 0).y) < 1)
      tryVerify(() => list.itemAtIndex(3) && Math.abs(list.itemAtIndex(3).mapToItem(list, 0, 24).y - list.height) < 1)

      const wideHeight = active.height
      view.width = 270
      tryVerify(() => active.height > wideHeight)
      verify(!active.truncated)
      tryVerify(() => Math.abs(active.mapToItem(list, 0, 0).y) < 1)

      hub.lyricIndex = 3
      tryCompare(list, "height", 72)
      tryVerify(() => Math.abs(list.currentItem.mapToItem(list, 0, 0).y) < 1)
      hub.motionEnabled = false
      hub.lyricIndex = 1
      tryVerify(() => list.height > 72)
      verify(!list.currentItem.truncated)
      tryVerify(() => Math.abs(list.currentItem.mapToItem(list, 0, 0).y) < 1)
    } finally {
      hub.lyricIndex = -1
      hub.lyricLines = original
      view.width = 418
    }
  }
  // Verify MusicView fits within the expanded island height budget and keeps transport buttons aligned at narrow width.
  function test_layout() {
    // Leave 90 px for the shell's header, tabs and insets inside a 460 px panel.
    verify(view.implicitHeight + 90 <= 460, String(view.implicitHeight))
    view.width = 270
    verify(waitForPolish(button("playPause").parent))
    const controls = ["shuffle", "previous", "rewind10", "playPause", "forward10", "next", "repeat"]
    let right = 0
    for (const name of controls) {
      const control = button(name)
      const left = control.mapToItem(view, 0, 0).x
      verify(control.visible && control.width > 0, name)
      verify(left >= right - 0.5, name)
      right = left + control.width
    }
    verify(right <= view.width + 0.5)
    view.width = 418
  }
  // Render a visual review snapshot of the populated MusicView session.
  function test_render_fixture() {
    waitForRendering(scene)
    grabImage(scene).save(Qt.resolvedUrl("../../review-assets/music-session-fixture.png").toString().replace(/^file:\/\//, ""))
  }
}
