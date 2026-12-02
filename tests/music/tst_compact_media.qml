// Qt Quick test suite for CompactMediaTitle marquee scrolling, lyric width expansion, and truncation safety.
import QtQuick
import QtTest
import "../.." as Island
import "../../IslandModel.js" as Model

TestCase {
  id: test
  name: "CompactMediaTitle"
  width: 1440; height: 100
  when: windowShown
  visible: true
  readonly property string longTitle: "RIZER - ចងចាំ //(Remember) // [Lyrics Song with a deliberately long title]"

  property bool lyricMode: false
  property real screenBudget: 1424
  readonly property real mediaChrome: 132
  readonly property var lyricLayout: Model.compactLayout({
    music: {active: true, fitContent: lyricMode},
    contentWidths: {music: label.implicitWidth + 78},
    agentIndicatorWidth: 54, availableWidth: 360, screenWidth: screenBudget
  })
  // Compact media pill host scene binding dynamic lyric layout width against screenBudget.
  Rectangle {
    id: scene
    width: test.lyricMode ? test.lyricLayout.width : 360; height: 26; radius: 13; color: "#202228"
    Rectangle { x: 12; y: 4; width: 18; height: 18; radius: 5; color: "#606060" }
    Island.CompactMediaTitle {
      id: label
      x: 38; width: 282; height: implicitHeight; anchors.verticalCenter: parent.verticalCenter
      font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; color: "#f6f6f6"
    }
    Text { x: scene.width - 32; width: 20; anchors.verticalCenter: parent.verticalCenter; text: "Ⅱ"; color: "#f6f6f6" }
  }
  // Reset compact title width, text, motion flag, and scroll state before each test.
  function init() {
    lyricMode = false; screenBudget = 1424
    label.width = 282; label.active = true; label.motionEnabled = true
    label.targetWidth = Qt.binding(function() { return label.width })
    label.visible = true; label.text = longTitle
    label.resetScroll()
  }
  // Verify long titles scroll horizontally when overflowing and reset cleanly when widened to fit.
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
  // Verify changing the track text resets scroll offset and stops scrolling when the new title fits.
  function test_track_change() {
    wait(1750)
    verify(label.offset < 0)
    label.text = "សូរិយា (អេតាសុីវិល)"
    compare(label.offset, 0)
    compare(label.scrolling, false)
  }
  // Verify overflowing titles loop continuously leftward and wrap smoothly across passes.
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
  // Verify deactivating the pill or disabling motion resets offset and suppresses scrolling.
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
  // Verify hidden, empty, zero-width, and markup-shaped titles stay safe and literal.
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
  // Verify lyric titles stay centered inside the growing pill and scroll only when narrower than targetWidth.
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
  // Helper enabling lyric-mode sizing on the compact pill scene.
  function enableLyric(text) {
    label.text = text
    lyricMode = true
    label.width = Qt.binding(function() { return Math.max(0, scene.width - test.mediaChrome) })
  }
  // Data rows covering standard, multi-script, RTL, oversized, and markup-literal lyric strings.
  function test_dynamic_lyric_width_data() {
    return [
      {tag: "normal", text: "A complete synthetic lyric line"},
      {tag: "long", text: "A longer synthetic lyric stays visible from its beginning to its ending"},
      {tag: "beyond-old-cap", text: "A synthetic line long enough to exceed the old seven hundred pixel cap at the normal font size"},
      {tag: "khmer", text: "សូរិយា ចងចាំ សូរិយា ចងចាំ"},
      {tag: "rtl", text: "هذا سطر تجريبي كامل لاختبار عرض الكلمات"},
      {tag: "literal", text: "<b>Literal synthetic lyric</b>"}
    ]
  }
  // Verify lyric lines expand the compact pill cleanly without truncation or unwanted scrolling.
  function test_dynamic_lyric_width(data) {
    enableLyric(data.text)
    wait(0)
    compare(scene.width, label.implicitWidth + mediaChrome)
    compare(label.width, label.implicitWidth)
    compare(label.overflow, 0)
    compare(label.scrolling, false)
    compare(label.font.pixelSize, 12)
    verify(scene.width <= screenBudget)
    label.motionEnabled = false
    compare(label.overflow, 0)
    compare(label.offset, 0)
  }
  // Verify lyric pills grow beyond 360 px and shrink back when returning to short lyrics or track titles.
  function test_lyric_grows_and_shrinks() {
    enableLyric("Short synthetic line")
    wait(0)
    var shortWidth = scene.width
    label.text = "A longer synthetic lyric stays visible from its beginning to its ending"
    wait(0)
    verify(scene.width > shortWidth)
    verify(scene.width > 360, "Lyrics must grow beyond the saved compact limit")
    compare(label.overflow, 0)
    label.text = "Short synthetic line"
    wait(0)
    compare(scene.width, shortWidth)
    lyricMode = false
    wait(0)
    verify(scene.width <= 360, "Other media must retain the saved width limit")
  }
  // Verify pill width clamps to screenBudget and falls back to scrolling only when exceeding screen bounds.
  function test_display_bounds() {
    enableLyric("An exceptionally long synthetic lyric. ".repeat(12))
    wait(0)
    compare(scene.width, screenBudget)
    verify(label.scrolling, "Only lines wider than the screen should scroll")
    screenBudget = 624
    wait(0)
    compare(scene.width, 624)
    label.text = "Short synthetic line"
    wait(0)
    compare(label.overflow, 0)
    compare(label.offset, 0)
  }
  // Capture visual regression snapshot of an expanded lyric-mode pill.
  function test_render_lyric_fixture() {
    enableLyric("A longer synthetic lyric stays visible from its beginning to its ending")
    waitForRendering(scene)
    grabImage(scene).save(Qt.resolvedUrl("../../review-assets/lyric-fit-synthetic.png").toString().replace(/^file:\/\//, ""))
  }
  // Capture visual regression snapshots at marquee scroll start and end offsets.
  function test_render_fixture() {
    waitForRendering(scene)
    grabImage(scene).save(Qt.resolvedUrl("../../review-assets/media-title-start.png").toString().replace(/^file:\/\//, ""))
    label.offset = -label.overflow
    waitForRendering(scene)
    grabImage(scene).save(Qt.resolvedUrl("../../review-assets/media-title-end.png").toString().replace(/^file:\/\//, ""))
  }
}
