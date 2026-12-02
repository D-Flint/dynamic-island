// QML driver for TimerState lifecycle and storage-failure runtime checks.
// Driven across isolated Quickshell restarts via ISLAND_TIMER_TEST_STAGE.
import QtQuick
import Quickshell

ShellRoot {
  id: root
  property int step: 0
  property string stage: Quickshell.env("ISLAND_TIMER_TEST_STAGE")
  // Minimal hub providing locale and the unique test title for completion notices.
  QtObject { id: fakeHub; property string timerLocale: "en_US"; function tr(key) { return key === "timerFinished" ? Quickshell.env("ISLAND_TIMER_TEST_TITLE") : key } }
  TimerState { id: timer; hub: fakeHub }
  // Execute the requested test stage once TimerState finishes initial file load.
  Timer {
    interval: 350; repeat: true; running: true
    onTriggered: {
      if (!timer.ready) return
      if (root.stage === "create") {
        if (root.step === 0) {
          if (!timer.setMinutes(1)) throw new Error("Cannot set minutes")
          timer.setLabel("Island timer runtime test")
          if (!timer.start()) throw new Error("Cannot start")
          root.step++
        } else if (root.step === 1) {
          if (!timer.pause() || timer.pausedMilliseconds <= 0) throw new Error("Cannot pause")
          root.step++
        } else { console.log("TIMER_RUNTIME_PASS create"); Qt.quit() }
      } else if (root.stage === "resume") {
        if (root.step === 0) {
          if (timer.phase !== "paused" || timer.label !== "Island timer runtime test") throw new Error("Paused state not restored")
          if (!timer.resume()) throw new Error("Cannot resume")
          timer.deadline = Date.now() + 300
          root.step++
        } else if (timer.phase === "completed") {
          root.step++
          if (root.step >= 3) { console.log("TIMER_RUNTIME_PASS resume"); Qt.quit() }
        }
      } else if (root.stage === "verify") {
        if (timer.phase !== "completed") throw new Error("Completion not restored")
        console.log("TIMER_RUNTIME_PASS verify"); Qt.quit()
      } else if (root.stage === "storage_failure") {
        if (root.step === 0) {
          if (!timer.setMinutes(1)) throw new Error("Cannot request save")
          root.step++
        } else if (timer.storageFailed) {
          console.log("TIMER_RUNTIME_PASS storage_failure"); Qt.quit()
        }
      }
    }
  }
}
