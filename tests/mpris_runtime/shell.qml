// QML runtime harness that drives MusicView controls against the mock MPRIS
// player on a private session bus and signals MPRIS_RUNTIME_PASS on completion.
import QtQuick
import Quickshell
import Quickshell.Services.Mpris

ShellRoot {
  // Minimal hub adapter exposing synthetic track progress, theme colors, and
  // no-op preference/i18n hooks needed to mount MusicView standalone.
  QtObject {
    id: testHub
    property var player: Mpris.players.values.length ? Mpris.players.values[0] : null
    property bool hasMedia: !!player
    property bool playing: !!player && player.isPlaying
    property bool hasMediaProgress: !!player && player.positionSupported
    property real mediaLength: 180
    property real mediaPosition: 30
    property bool lyricsVisible: false
    property bool preferencesReady: true
    property int lyricIndex: -1
    property var lyricLines: []
    property string lyricLine: ""
    property string lyricStatus: "unavailable"
    property color accent: "white"
    property color ink: "white"
    property color mutedInk: "gray"
    property bool motionEnabled: false
    function tr(key) { return key === "playbackPosition" ? "%1 of %2" : key }
    function formatTime(seconds) { return String(seconds) }
    function savePreferences() {}
  }
  MusicView { id: musicView; hub: testHub; width: 420 }
  // Recursively locate a child control by objectName so the timer can invoke
  // its real click, activate, or Accessible action handlers.
  function findItem(item, name) {
    if (item.objectName === name) return item
    for (let child of item.children || []) {
      let found = findItem(child, name)
      if (found) return found
    }
    return null
  }
  id: root
  // Wait for the private Synthetic Track player to appear, run paused seek
  // jumps first, then exercise playback, seek, shuffle, and repeat controls.
  Timer {
    interval: 250; repeat: true; running: true
    property int ticks: 0
    property int step: 0
    onTriggered: {
      ticks++
      if (!Mpris.players.values.length) return
      let player = Mpris.players.values[0]
      if (player.trackTitle !== "Synthetic Track" || !player.canSeek || !player.canGoNext || !player.canGoPrevious) return
      if (step === 0) {
        // Issue both jumps while paused so the private player's position starts at exactly 30 seconds.
        root.findItem(musicView, "rewind10").activate()
        root.findItem(musicView, "forward10").activate()
        root.findItem(musicView, "playPause").clicked()
        step = 1
        return
      }
      if (!player.isPlaying) return
      root.findItem(musicView, "playPause").clicked()
      root.findItem(musicView, "next").clicked()
      root.findItem(musicView, "previous").clicked()
      root.findItem(musicView, "seek").Accessible.increaseAction()
      if (!root.findItem(musicView, "shuffle").visible || !root.findItem(musicView, "repeat").visible) throw new Error("Supported controls missing")
      root.findItem(musicView, "shuffle").clicked()
      root.findItem(musicView, "repeat").clicked()
      console.log("MPRIS_RUNTIME_PASS")
      running = false
      Qt.callLater(function() { Qt.quit() })
    }
  }
}
