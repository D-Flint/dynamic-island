// Lightweight Canvas-drawn open arc that spins continuously while an agent or provider is working.
import QtQuick
import qs.Commons

Canvas {
  id: ring
  objectName: "activityRing"
  // Motion preference, effective animation gate, and default 12px badge size.
  property bool motion: true
  readonly property bool animating: visible && motion
  width: 12; height: 12
  // Paint a monochrome 270-degree rounded arc for the spinner.
  onPaint: {
    var ctx = getContext("2d")
    ctx.clearRect(0, 0, width, height)
    ctx.strokeStyle = "#dedede"; ctx.lineWidth = 1.5; ctx.lineCap = "round"
    ctx.beginPath(); ctx.arc(width / 2, height / 2, 4.5, -Math.PI / 2, Math.PI * 0.9); ctx.stroke()
  }
  // Infinite rotation loop that resets angle to zero whenever motion stops or the ring hides.
  RotationAnimation on rotation {
    running: ring.animating; from: 0; to: 360; duration: Style.duration(1400); loops: Animation.Infinite
  }
  onAnimatingChanged: if (!animating) rotation = 0
}
