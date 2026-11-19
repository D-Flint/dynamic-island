import QtQuick
import QtTest
import "../.." as Island

TestCase {
  id: test
  name: "CompactMediaTitle"
  width: 400; height: 100
  when: windowShown
  visible: true
  readonly property string longTitle: "RIZER - ចងចាំ //(Remember) // [Lyrics Song with a deliberately long title]"

  Rectangle {
    id: scene
    width: 360; height: 26; radius: 13; color: "#202228"
    Rectangle { x: 12; y: 4; width: 18; height: 18; radius: 5; color: "#606060" }
    Island.CompactMediaTitle {
      id: label
      x: 38; width: 282; height: implicitHeight; anchors.verticalCenter: parent.verticalCenter
      font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; color: "#f6f6f6"
    }
    Text { x: 328; width: 20; anchors.verticalCenter: parent.verticalCenter; text: "Ⅱ"; color: "#f6f6f6" }
  }
  function init() {
    label.width = 282; label.active = true; label.motionEnabled = true
    label.targetWidth = Qt.binding(function() { return label.width })
    label.visible = true; label.text = longTitle
    label.resetScroll()
  }
  function test_overflow_and_resize() {
    verify(label.scrolling)
    compare(label.offset, 0)
    wait(1750)
    verify(label.offset < 0, "Overflow must reveal the rest of the title")
    verify(label.offset > -label.overflow)
    label.width = label.implicitWidth
    compare(label.scrolling, false)
    compare(label.offset, 0)
  }
  function test_track_change() {
    wait(1750)
    verify(label.offset < 0)
    label.text = "សូរិយា (អេតាសុីវិល)"
    compare(label.offset, 0)
    compare(label.scrolling, false)
  }
  function test_continuous_leftward_loop() {
    label.text = "Loop"
    label.width = 10
    label.resetScroll()
    wait(200)
    var first = label.offset
    wait(200)
    verify(label.offset < first, "Title must move to the left")
    var wrapped = false
    var previous = label.offset
    for (var i = 0; i < 40 && !wrapped; i++) {
      wait(100)
      wrapped = label.offset > previous
      previous = label.offset
    }
    verify(wrapped, "Title must repeat after one continuous pass")
    wait(200)
    verify(label.offset < previous, "Title must continue leftward after wrapping")
  }
  function test_stop_and_reduced_motion() {
    wait(1750)
    verify(label.offset < 0)
    label.active = false
    compare(label.scrolling, false)
    compare(label.offset, 0)
    label.active = true
    label.motionEnabled = false
    compare(label.scrolling, false)
    compare(label.offset, 0)
    wait(100)
    compare(label.offset, 0)
  }
  function test_hidden_and_empty() {
    label.visible = false
    compare(label.scrolling, false)
    label.visible = true
    verify(label.scrolling)
    label.text = ""
    compare(label.scrolling, false)
    compare(label.implicitWidth, 0)
    label.text = "<img src='https://example.invalid'>"
    verify(label.implicitWidth > 0, "Markup-shaped titles must remain literal text")
    label.width = 0
    compare(label.scrolling, false)
  }
  function test_lyric_stays_centered_during_resize() {
    label.text = "A synthetic line that fits once the compact pill finishes growing"
    label.targetWidth = label.implicitWidth
    label.width = label.targetWidth / 2
    const title = label.children[0]
    verify(label.overflow > 0)
    compare(label.scrolling, false)
    compare(title.x + title.width / 2, label.width / 2)

    label.width = label.targetWidth
    label.text = "Short line"
    label.targetWidth = label.implicitWidth
    compare(title.x + title.width / 2, label.width / 2)
    label.width = (label.width + label.targetWidth) / 2
    compare(title.x + title.width / 2, label.width / 2)

    label.targetWidth = 20
    label.width = 20
    verify(label.scrolling, "Lyrics wider than the available space must still scroll")
  }
  function test_render_fixture() {
    waitForRendering(scene)
    grabImage(scene).save(Qt.resolvedUrl("../../review-assets/media-title-start.png").toString().replace(/^file:\/\//, ""))
    label.offset = -label.overflow
    waitForRendering(scene)
    grabImage(scene).save(Qt.resolvedUrl("../../review-assets/media-title-end.png").toString().replace(/^file:\/\//, ""))
  }
}
