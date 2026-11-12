import QtQuick
import Quickshell
import Quickshell.Services.Mpris

ShellRoot {
  Timer {
    interval: 250; repeat: true; running: true
    property int ticks: 0
    property int step: 0
    onTriggered: {
      ticks++
      if (!Mpris.players.values.length) return
      let player = Mpris.players.values[0]
      if (player.trackTitle !== "Synthetic Track" || !player.canSeek || !player.canGoNext || !player.canGoPrevious) return
      if (step === 0) { player.togglePlaying(); step = 1; return }
      if (!player.isPlaying) return
      player.togglePlaying(); player.next(); player.previous(); player.seek(5)
      console.log("MPRIS_RUNTIME_PASS")
      running = false
      Qt.callLater(function() { Qt.quit() })
    }
  }
}
