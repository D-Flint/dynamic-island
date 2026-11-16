import QtQuick
import qs.Commons

Canvas {
  id: ring
  objectName: "activityRing"
  property bool motion: true
  readonly property bool animating: visible && motion
  width: 12; height: 12
  onPaint: {
    var ctx = getContext("2d")
    ctx.clearRect(0, 0, width, height)
    ctx.strokeStyle = "#dedede"; ctx.lineWidth = 1.5; ctx.lineCap = "round"
    ctx.beginPath(); ctx.arc(width / 2, height / 2, 4.5, -Math.PI / 2, Math.PI * 0.9); ctx.stroke()
  }
  RotationAnimation on rotation {
    running: ring.animating; from: 0; to: 360; duration: Style.duration(1400); loops: Animation.Infinite
  }
  onAnimatingChanged: if (!animating) rotation = 0
}
