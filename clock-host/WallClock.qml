import QtQuick
import "Model.js" as Model

// Epoch-aligned timer for Dynamic Island's clock-host widget and calendar panel.
// Stands in for Quickshell's SystemClock, which schedules its next tick from
// local wall time. In the hour repeated when daylight saving ends, that target
// resolves to the first pass through the hour, so the delay comes out negative,
// QTimer rearms at 1 ms with a warning, and the log floods for the whole hour.
// Epoch milliseconds never repeat, so every delay here stays within one step.
Timer {
  id: root

  // Milliseconds between ticks: 1000 to show seconds, 60000 for minutes.
  property int step: 60000
  property date date: new Date()

  // Align each timer cycle to the next whole step boundary (1 s or 1 min).
  function arm() {
    interval = Model.msUntilNextTick(Date.now(), step)
    restart()
  }

  // A timer started before suspend keeps counting down that old interval, so
  // after a wake (or a stepped system clock) the label stays stale until the
  // next tick. Re-read now and arm the next tick from here.
  function resync() {
    date = new Date()
    arm()
  }

  onStepChanged: arm()
  onTriggered: {
    date = new Date()
    arm()
  }
  Component.onCompleted: arm()
}
