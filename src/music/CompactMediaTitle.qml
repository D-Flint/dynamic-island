// Compact-bar media title that centers when it fits and loops as a marquee when wider than targetWidth.
import QtQuick
import qs.Commons

Item {
  id: root
  // Text styling, motion gating, overflow measurement, and continuous scroll distance.
  property alias text: title.text
  property alias font: title.font
  property alias color: title.color
  property bool motionEnabled: true
  property bool active: true
  property real targetWidth: width
  property real offset: 0
  readonly property bool fitsTarget: implicitWidth <= targetWidth
  readonly property real overflow: Math.max(0, implicitWidth - width)
  readonly property real loopDistance: implicitWidth + 32
  readonly property bool scrolling: active && visible && motionEnabled && width > 0 && overflow > 0 && !fitsTarget
  implicitWidth: Math.ceil(Math.max(measure.advanceWidth, measure.boundingRect.width))
  implicitHeight: title.implicitHeight
  clip: true

  // Reset and restart the marquee loop whenever text, overflow, or active scrolling changes.
  function resetScroll() {
    travel.stop()
    offset = 0
    if (scrolling) travel.start()
  }
  onTextChanged: resetScroll()
  onOverflowChanged: resetScroll()
  onScrollingChanged: resetScroll()

  // Text measurement, primary and trailing duplicate labels for seamless wrap, and constant-speed loop animation.
  TextMetrics { id: measure; text: title.text; font: title.font }
  Text {
    id: title
    textFormat: Text.PlainText
    width: root.fitsTarget ? root.implicitWidth : root.scrolling ? Math.max(root.width, root.implicitWidth) : root.width
    x: root.fitsTarget ? (root.width - width) / 2 : 0
    anchors.verticalCenter: parent.verticalCenter
    elide: root.fitsTarget || root.scrolling ? Text.ElideNone : Text.ElideRight
    wrapMode: Text.NoWrap
    transform: Translate { x: root.offset }
  }
  Text {
    visible: root.scrolling
    text: title.text; font: title.font; color: title.color
    textFormat: Text.PlainText
    width: root.implicitWidth
    anchors.verticalCenter: parent.verticalCenter
    wrapMode: Text.NoWrap
    transform: Translate { x: root.offset + root.loopDistance }
  }
  NumberAnimation {
    id: travel
    loops: Animation.Infinite
    target: root; property: "offset"; from: 0; to: -root.loopDistance
    duration: Style.duration(Math.max(300, root.loopDistance / 24 * 1000))
    easing.type: Easing.Linear
  }
}
