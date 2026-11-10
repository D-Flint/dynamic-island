import QtQuick
import qs.Commons

Item {
  id: root
  property alias text: title.text
  property alias font: title.font
  property alias color: title.color
  property bool motionEnabled: true
  property bool active: true
  property real offset: 0
  readonly property real overflow: Math.max(0, implicitWidth - width)
  readonly property bool scrolling: active && visible && motionEnabled && width > 0 && overflow > 0
  implicitWidth: Math.ceil(Math.max(measure.advanceWidth, measure.boundingRect.width))
  implicitHeight: title.implicitHeight
  clip: true

  function resetScroll() {
    travel.stop()
    offset = 0
    if (scrolling) travel.start()
  }
  onTextChanged: resetScroll()
  onOverflowChanged: resetScroll()
  onScrollingChanged: resetScroll()

  TextMetrics { id: measure; text: title.text; font: title.font }
  Text {
    id: title
    textFormat: Text.PlainText
    width: root.scrolling ? Math.max(root.width, root.implicitWidth) : root.width
    anchors.verticalCenter: parent.verticalCenter
    elide: root.scrolling ? Text.ElideNone : Text.ElideRight
    wrapMode: Text.NoWrap
    transform: Translate { x: -root.offset }
  }
  SequentialAnimation {
    id: travel
    loops: Animation.Infinite
    PauseAnimation { duration: Style.duration(1400) }
    NumberAnimation {
      target: root; property: "offset"; from: 0; to: root.overflow
      duration: Style.duration(Math.max(300, root.overflow / 24 * 1000))
      easing.type: Easing.Linear
    }
    PauseAnimation { duration: Style.duration(1400) }
    NumberAnimation {
      target: root; property: "offset"; from: root.overflow; to: 0
      duration: Style.duration(Math.max(300, root.overflow / 24 * 1000))
      easing.type: Easing.Linear
    }
  }
}
