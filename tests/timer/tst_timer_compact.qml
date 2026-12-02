// Qt Quick test suite for TimerCompact pause/resume button state, keyboard activation, and disabled guard.
import QtQuick
import QtTest
import "../.." as Island

TestCase {
  id: test
  name: "TimerCompact"
  width: 240; height: 60; visible: true; when: windowShown
  // Mock timer model and hub stub wired to TimerCompact.
  QtObject {
    id: fakeTimer
    property bool active: true
    property bool paused: false
    property string displayTime: "5:00"
    property string label: "Break"
    property string endTime: "18:00"
    property int pauses: 0
    property int resumes: 0
    function pause() { pauses++; paused = true }
    function resume() { resumes++; paused = false }
  }
  QtObject {
    id: testHub
    property var timerState: fakeTimer
    property color ink: "white"
    property color mutedInk: "gray"
    property color accent: "white"
    property bool motionEnabled: false
    function tr(key) { return key }
  }
  Island.TimerCompact { id: view; hub: testHub; width: 200; height: 40 }
  // Locate the accessible pause/resume button inside TimerCompact.
  function control() {
    return view.children.find(child => child.Accessible.role === Accessible.Button)
  }
  // Reset mock timer counters and active/paused state before each test.
  function init() { fakeTimer.active = true; fakeTimer.paused = false; fakeTimer.pauses = 0; fakeTimer.resumes = 0; wait(0) }
  // Verify pointer click and Space key toggle pause/resume labels and inactive state disables presses.
  function test_pause_resume_and_disabled() {
    let button = control()
    verify(button); compare(button.Accessible.name, "timerPause")
    mouseClick(button); compare(fakeTimer.pauses, 1); compare(button.Accessible.name, "timerResume")
    button.forceActiveFocus(); keyClick(Qt.Key_Space); compare(fakeTimer.resumes, 1)
    fakeTimer.active = false; verify(!button.enabled)
    button.Accessible.pressAction(); compare(fakeTimer.pauses, 1)
  }
}
