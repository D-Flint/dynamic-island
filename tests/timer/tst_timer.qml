// Qt Quick test suite for TimerState bounds clamping, lifecycle phases, persistence restore, and expiry notifications.
import QtQuick
import QtTest
import "../.." as Island

TestCase {
  name: "TimerState"
  when: windowShown
  width: 400; height: 300
  // Hub stub and TimerState factory for isolated timer testing.
  QtObject { id: testHub; property string timerLocale: "en_US"; function tr(key) { return key } }
  Component { id: timerComponent; Island.TimerState { hub: testHub } }
  property var timer

  // Create a fresh TimerState instance and wait for initial ready state before each test.
  function init() {
    timer = timerComponent.createObject(this)
    verify(timer !== null)
    tryVerify(function() { return timer.ready }, 3000)
    if (timer.active) verify(timer.cancel())
  }
  // Cancel any active timer and destroy the TimerState instance after each test.
  function cleanup() { if (timer.active) timer.cancel(); timer.destroy() }
  // Verify minute clamping [1, 1440], NaN rejection, label bidi/newline sanitization, and time formatting.
  function test_bounds_and_labels() {
    verify(timer.setMinutes(-10)); compare(timer.minutes, 1)
    verify(timer.setMinutes(2000)); compare(timer.minutes, 1440)
    verify(!timer.setMinutes(NaN)); compare(timer.minutes, 1440)
    timer.setLabel("  hello\u202eworld\n  "); compare(timer.label, "hello world")
    compare(timer.formatTime(59), "0:59")
    compare(timer.formatTime(3601), "1:00:01")
  }
  // Verify start, pause, resume, and cancel transitions lock edits while active and preserve remaining time.
  function test_start_pause_resume_cancel() {
    verify(timer.setMinutes(1)); timer.setLabel("test")
    verify(timer.start()); compare(timer.phase, "running")
    verify(timer.deadline > Date.now()); verify(!timer.start())
    verify(!timer.setMinutes(5)); timer.setLabel("ignored"); compare(timer.label, "test")
    wait(300); verify(timer.pause()); compare(timer.phase, "paused")
    let remaining = timer.pausedMilliseconds
    wait(300); compare(timer.pausedMilliseconds, remaining)
    verify(timer.resume()); compare(timer.phase, "running")
    verify(Math.abs(timer.deadline - Date.now() - remaining) < 1000)
    verify(timer.cancel()); compare(timer.phase, "idle"); verify(!timer.cancel())
  }
  // Verify reaching deadline transitions to completed, persists state, sends notify-send once, and ignores duplicate complete().
  function test_completion_once() {
    verify(timer.setMinutes(1)); verify(timer.start())
    timer.deadline = Date.now() - 1
    tryCompare(timer, "phase", "completed", 2000)
    verify(!timer.active); compare(timer.remainingSeconds, 0)
    let file = findChild(timer, "testFile")
    let process = findChild(timer, "testProcess")
    compare(JSON.parse(file.content).phase, "completed")
    verify(process.running); compare(process.command[0], "notify-send")
    compare(process.command[5], "timerFinished")
    timer.complete(); compare(timer.phase, "completed")
  }
  // Verify paused timer JSON restores remaining duration and malformed JSON falls back to idle.
  function test_restore_saved_state() {
    let file = findChild(timer, "testFile")
    timer.ready = false
    file.content = JSON.stringify({version: 1, phase: "paused", totalSeconds: 300,
      pausedMilliseconds: 125000, minutes: 5, label: "Break"})
    file.loaded()
    verify(timer.ready); compare(timer.phase, "paused")
    compare(timer.remainingSeconds, 125); compare(timer.label, "Break")
    verify(timer.resume()); verify(timer.deadline > Date.now())
    verify(timer.cancel())
    timer.ready = false; file.content = "{bad json"; file.loaded()
    verify(timer.ready); compare(timer.phase, "idle")
  }
  // Verify restoring a running timer whose deadline already passed completes immediately and notifies once.
  function test_restore_expired_timer() {
    let file = findChild(timer, "testFile")
    timer.ready = false
    file.content = JSON.stringify({version: 1, phase: "running", totalSeconds: 60,
      deadline: Date.now() - 1000, minutes: 1, label: "Expired"})
    file.loaded()
    compare(timer.phase, "completed")
    compare(JSON.parse(file.content).phase, "completed")
    compare(findChild(timer, "testProcess").command[6], "Expired")
  }
  // Verify storageFailed flag tracks FileView saveFailed and clears on subsequent saved().
  function test_storage_failure_and_recovery() {
    let file = findChild(timer, "testFile")
    verify(!timer.storageFailed)
    file.saveFailed(); verify(timer.storageFailed)
    file.saved(); verify(!timer.storageFailed)
  }
  // Verify invalid version, negative duration, or out-of-range persisted timers fall back to idle without notifying.
  function test_invalid_persisted_timer_is_not_started() {
    let file = findChild(timer, "testFile")
    let invalid = [
      {version: 2, phase: "running", totalSeconds: 60, deadline: Date.now() + 1000},
      {version: 1, phase: "paused", totalSeconds: 60, pausedMilliseconds: 61000},
      {version: 1, phase: "running", totalSeconds: 60, deadline: Date.now() + 90000000},
      {version: 1, phase: "running", totalSeconds: -1, deadline: Date.now() + 1000}
    ]
    for (let saved of invalid) {
      timer.ready = false; file.content = JSON.stringify(saved); file.loaded()
      verify(timer.ready); compare(timer.phase, "idle"); verify(!timer.active)
      verify(!findChild(timer, "testProcess").running)
    }
  }
  // Verify restoring an already-completed timer receipt does not re-trigger notify-send.
  function test_completed_receipt_does_not_repeat_notification() {
    let file = findChild(timer, "testFile")
    timer.ready = false
    file.content = JSON.stringify({version: 1, phase: "completed", totalSeconds: 60, minutes: 1})
    file.loaded()
    compare(timer.phase, "completed")
    verify(!findChild(timer, "testProcess").running)
  }
}
