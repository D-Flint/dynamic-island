// Expanded music panel showing track metadata, animated seek bar, transport controls, and synced lyrics.
import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Mpris
import qs.Commons
import "MusicModel.js" as Music

Column {
  id: view
  required property var hub
  readonly property var prefs: hub.preferences
  spacing: 6
  property color accent: "#909090"
  readonly property bool scrubbing: seek.scrubbing
  readonly property bool timedLyrics: !!hub.player && hub.player.positionSupported && hub.lyricStatus === "ready" && hub.lyricLines.length > 0
  // Shared text styling and flexible-width transport button defaults.
  component Caption: Text {
    textFormat: Text.PlainText; font.family: Style.font.family
    font.pixelSize: 12; color: view.hub.ink
  }
  component TransportButton: IslandButton {
    hub: view.hub
    // Let the transport row fit narrower panels while keeping the same order.
    Layout.fillWidth: true
  }
  // Album artwork (local file URLs only) alongside track title, artist, and playback state.
  Row {
    width: parent.width; spacing: 18
    Rectangle {
      width: Math.min(120, view.width * 0.34); height: width; radius: 16
      color: "#1c1c1c"; clip: true
      Image {
        id: art
        anchors.fill: parent
        source: view.hub.player && /^file:/.test(view.hub.player.trackArtUrl) ? view.hub.player.trackArtUrl : ""
        fillMode: Image.PreserveAspectCrop; asynchronous: true
      }
      Caption { anchors.centerIn: parent; text: "󰝚"; font.pixelSize: 34; color: view.accent; visible: art.status !== Image.Ready }
    }
    Column {
      width: parent.width - parent.children[0].width - 18; anchors.verticalCenter: parent.verticalCenter; spacing: 7
      Caption { width: parent.width; text: view.hub.hasMedia && view.hub.player ? view.hub.player.trackTitle : view.hub.tr("noTrack"); font.pixelSize: 19; font.bold: true; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight }
      Caption { width: parent.width; text: view.hub.player ? view.hub.player.trackArtist : ""; color: view.hub.mutedInk; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight }
      Caption { width: parent.width; text: view.hub.tr(view.hub.playing ? "nowPlaying" : "paused"); color: view.accent; font.pixelSize: 11 }
    }
  }
  // Interactive seek bar with smooth playback interpolation, animated waveform, and time labels.
  Column {
    width: parent.width; spacing: 0
    Item {
      id: seek
      objectName: "seek"
      width: parent.width; height: 24
      activeFocusOnTab: enabled; enabled: view.hub.hasMediaProgress && !!view.hub.player && view.hub.player.canSeek
      // Playback progress, scrub preview state, and waveform animation flags.
      readonly property bool motionEnabled: view.hub.motionEnabled && Style.duration(1) > 0
      readonly property bool smoothPlayback: visible && motionEnabled && view.hub.playing && view.hub.hasMediaProgress
      readonly property real position: view.hub.mediaPosition
      readonly property real fraction: view.hub.hasMediaProgress ? Math.max(0, Math.min(1, position / view.hub.mediaLength)) : 0
      readonly property string trackId: view.hub.player ? (view.hub.player.uniqueId || "") : ""
      readonly property bool scrubbing: seekPointer.pressed && previewPosition >= 0
      readonly property bool highlighted: enabled && (seekHover.hovered || scrubbing)
      readonly property real displayedFraction: previewPosition >= 0 ? Math.min(1, previewPosition / view.hub.mediaLength) : shownFraction
      readonly property real playedWidth: width * displayedFraction
      readonly property bool waveActive: smoothPlayback && view.enabled && previewPosition < 0 && playedWidth > track.height
      property real previewPosition: -1
      property real previousPosition: position
      property real shownFraction: 0

      // Scrub preview tracking, MPRIS seek dispatch, and smooth progress interpolation.
      function previewAt(x) {
        const candidate = Music.seekPosition(x / width, view.hub.mediaLength)
        previewPosition = candidate === null ? -1 : candidate
      }
      function clearPreview() {
        seekConfirmation.stop()
        previewPosition = -1
      }
      function commitSeek(targetPosition) {
        previewPosition = targetPosition
        seekConfirmation.restart()
        view.hub.player.position = targetPosition
      }
      function seekBy(seconds) {
        // Continue from a pending jump so quick presses accumulate before the player replies.
        const start = seekConfirmation.running ? previewPosition : view.hub.player.position
        const length = view.hub.mediaLength
        const target = Music.seekPosition((start + seconds) / length, length)
        if (target !== null && target !== start) commitSeek(target)
      }
      function settleProgress() {
        progressMotion.stop()
        shownFraction = fraction
      }
      onFractionChanged: {
        const advance = position - previousPosition
        previousPosition = position
        if (seekConfirmation.running && Math.abs(position - previewPosition) <= 0.25) {
          settleProgress()
          clearPreview()
          return
        }
        // Blend ordinary playback samples and settle seeks or timeline changes immediately.
        if (!smoothPlayback || advance <= 0 || advance > 0.25) {
          settleProgress()
          return
        }
        progressMotion.stop()
        progressMotion.to = fraction
        progressMotion.start()
      }
      onTrackIdChanged: { clearPreview(); settleProgress() }
      onEnabledChanged: if (!enabled) clearPreview()
      onVisibleChanged: if (!visible) clearPreview()
      onSmoothPlaybackChanged: if (!smoothPlayback) settleProgress()
      Component.onCompleted: settleProgress()
      Connections {
        target: view.hub
        function onPlayerChanged() { seek.clearPreview(); seek.settleProgress() }
        function onMediaLengthChanged() { seek.settleProgress() }
      }
      NumberAnimation {
        id: progressMotion
        target: seek; property: "shownFraction"
        duration: Style.duration(50)
        easing.type: Easing.Linear
      }
      // Keep the released position visible until MPRIS reports it or times out.
      Timer { id: seekConfirmation; interval: 1000; onTriggered: seek.clearPreview() }

      // Screen-reader slider actions and left/right arrow 5-second keyboard seeking.
      Accessible.role: Accessible.Slider; Accessible.name: view.hub.tr("seek")
      Accessible.description: view.hub.hasMediaProgress ? view.hub.tr("playbackPosition").arg(view.hub.formatTime(view.hub.mediaPosition)).arg(view.hub.formatTime(view.hub.mediaLength)) : view.hub.tr("positionUnavailable")
      Accessible.onIncreaseAction: if (enabled) view.hub.player.seek(5)
      Accessible.onDecreaseAction: if (enabled) view.hub.player.seek(-5)
      Keys.onLeftPressed: view.hub.player.seek(-5)
      Keys.onRightPressed: view.hub.player.seek(5)
      // Progress track that expands on hover/scrub and renders an animated sine wave while playing.
      Rectangle {
        id: track
        objectName: "seekTrack"
        anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 5; color: "transparent"
        transform: Scale {
          origin.y: track.height / 2
          yScale: seek.highlighted ? 1.4 : 1
          Behavior on yScale { NumberAnimation { duration: seek.motionEnabled ? Style.duration(140) : 0; easing.type: Easing.OutCubic } }
        }
        Rectangle {
          // Overlap the rounded ends so the wave meets the remaining track at its centerline.
          x: Math.max(0, seek.playedWidth - track.height / 2)
          visible: seek.playedWidth < track.width
          width: track.width - x; height: track.height; radius: 3; color: "#2d2d2d"
        }
        Rectangle {
          visible: !wave.visible
          width: seek.playedWidth; height: track.height; radius: 3; color: view.accent
        }
        Canvas {
          id: wave
          objectName: "seekWave"
          width: track.width; height: 14
          anchors.verticalCenter: track.verticalCenter
          visible: seek.motionEnabled && view.enabled && amplitude > 0 && seek.playedWidth > track.height
          property real phase: 0
          property real amplitude: seek.waveActive ? 3.2 : 0
          readonly property real playedWidth: seek.playedWidth
          readonly property color strokeColor: view.accent
          readonly property real wavelength: 28
          readonly property real cycle: 2 * Math.PI

          Behavior on amplitude {
            enabled: seek.motionEnabled && seek.visible && view.enabled && view.hub.hasMediaProgress
            NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
          }
          FrameAnimation {
            running: seek.waveActive
            onTriggered: wave.phase = (wave.phase + frameTime * 1000 / Style.duration(800) * wave.cycle) % wave.cycle
          }
          onPhaseChanged: if (visible) requestPaint()
          onAmplitudeChanged: if (visible) requestPaint()
          onPlayedWidthChanged: if (visible) requestPaint()
          onStrokeColorChanged: if (visible) requestPaint()
          onVisibleChanged: if (visible) requestPaint()
          onPaint: {
            const ctx = getContext("2d")
            const center = height / 2
            const start = track.height / 2
            const end = playedWidth - start
            ctx.clearRect(0, 0, width, height)
            ctx.lineWidth = track.height
            ctx.lineCap = "round"
            ctx.strokeStyle = strokeColor
            ctx.beginPath()
            ctx.moveTo(start, center)
            for (let x = start + 2; x < end; x += 2) {
              const offset = x - start
              const taper = Math.min(1, offset / 10, (end - x) / 10)
              ctx.lineTo(x, center + amplitude * taper * Math.sin(offset / wavelength * cycle - phase))
            }
            ctx.lineTo(end, center)
            ctx.stroke()
          }
        }
      }
      // Draggable seek thumb, keyboard focus outline, and pointer scrubbing handlers.
      Rectangle {
        objectName: "seekThumb"
        width: 12; height: width; radius: width / 2
        anchors.verticalCenter: parent.verticalCenter
        x: Math.max(0, Math.min(seek.width - width, seek.width * seek.displayedFraction - width / 2))
        color: view.hub.ink
        opacity: seek.highlighted ? 1 : 0
        scale: 0.95 + 0.05 * opacity
        Behavior on opacity { NumberAnimation { duration: seek.motionEnabled ? Style.duration(140) : 0; easing.type: Easing.OutCubic } }
      }
      Rectangle { anchors.fill: parent; radius: 5; color: "transparent"; border.width: parent.activeFocus ? 1 : 0; border.color: view.accent }
      HoverHandler {
        id: seekHover
        enabled: seek.enabled
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.Stylus
      }
      MouseArea {
        id: seekPointer
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        preventStealing: true
        onPressed: function(mouse) {
          seek.clearPreview()
          seek.previewAt(mouse.x)
        }
        onPositionChanged: function(mouse) { if (seek.scrubbing) seek.previewAt(mouse.x) }
        onReleased: function(mouse) {
          if (seek.previewPosition < 0 || !seek.enabled || !seek.visible) return
          seek.previewAt(mouse.x)
          if (seek.previewPosition < 0) return
          seek.commitSeek(seek.previewPosition)
        }
        onCanceled: seek.clearPreview()
      }
    }
    // Elapsed and total track duration labels using tabular numerals.
    Row {
      width: parent.width
      Caption { width: parent.width / 2; text: view.hub.hasMediaProgress ? view.hub.formatTime(seek.previewPosition >= 0 ? seek.previewPosition : seek.position) : "—"; color: view.hub.mutedInk; font.pixelSize: 10; font.features: { "tnum": 1 } }
      Caption { width: parent.width / 2; horizontalAlignment: Text.AlignRight; text: view.hub.hasMediaProgress ? view.hub.formatTime(view.hub.mediaLength) : "—"; color: view.hub.mutedInk; font.pixelSize: 10; font.features: { "tnum": 1 } }
    }
  }
  // MPRIS playback controls: shuffle, previous, -10s, play/pause, +10s, next, and repeat.
  RowLayout {
    anchors.horizontalCenter: parent.horizontalCenter
    width: Math.min(view.width, implicitWidth); spacing: 8
    TransportButton { objectName: "shuffle"; checkable: true; text: "󰒟"; accessibleName: hub.tr("shuffle"); visible: !!hub.player && hub.player.shuffleSupported; enabled: !!hub.player && hub.player.canControl; selected: !!hub.player && hub.player.shuffle; accent: view.accent; onClicked: hub.player.shuffle = !hub.player.shuffle }
    TransportButton { objectName: "previous"; text: "󰒮"; accessibleName: hub.tr("previous"); enabled: !!hub.player && hub.player.canGoPrevious; onClicked: hub.player.previous() }
    TransportButton {
      objectName: "rewind10"
      Layout.minimumWidth: 32
      text: "󰴪"; textSize: 18; accessibleName: hub.tr("rewind10")
      enabled: seek.enabled
      onClicked: seek.seekBy(-10)
    }
    TransportButton { objectName: "playPause"; Layout.preferredWidth: 58; Layout.preferredHeight: 40; text: hub.playing ? "󰏤" : "󰐊"; accessibleName: hub.tr(hub.playing ? "pause" : "play"); primary: true; accent: view.accent; enabled: !!hub.player && hub.player.canTogglePlaying; onClicked: hub.player.togglePlaying() }
    TransportButton {
      objectName: "forward10"
      Layout.minimumWidth: 32
      text: "󰵱"; textSize: 18; accessibleName: hub.tr("forward10")
      enabled: seek.enabled
      onClicked: seek.seekBy(10)
    }
    TransportButton { objectName: "next"; text: "󰒭"; accessibleName: hub.tr("next"); enabled: !!hub.player && hub.player.canGoNext; onClicked: hub.player.next() }
    TransportButton { objectName: "repeat"; checkable: true; text: hub.player && hub.player.loopState === MprisLoopState.Track ? "󰑘" : "󰑖"; accessibleName: hub.tr(!hub.player || hub.player.loopState === MprisLoopState.None ? "repeatOff" : hub.player.loopState === MprisLoopState.Playlist ? "repeatPlaylist" : "repeatTrack"); visible: !!hub.player && hub.player.loopSupported; enabled: !!hub.player && hub.player.canControl; selected: !!hub.player && hub.player.loopState !== MprisLoopState.None; accent: view.accent; onClicked: hub.player.loopState = hub.player.loopState === MprisLoopState.None ? MprisLoopState.Playlist : hub.player.loopState === MprisLoopState.Playlist ? MprisLoopState.Track : MprisLoopState.None }
  }
  // Header row for toggling the synced lyrics display preference.
  Row {
    width: parent.width
    Caption { width: parent.width - 100; anchors.verticalCenter: parent.verticalCenter; text: view.hub.tr("syncedLyrics"); color: view.hub.mutedInk; font.pixelSize: 11 }
    IslandButton { objectName: "lyricsToggle"; checkable: true; hub: view.hub; width: 100; height: 28; text: hub.tr(view.prefs.lyricsVisible ? "hideLyrics" : "showLyrics"); selected: view.prefs.lyricsVisible; accent: view.accent; onClicked: view.prefs.setLyricsVisible(!view.prefs.lyricsVisible) }
  }
  // Auto-scrolling synced lyrics list with a fallback status caption when lyrics are unavailable.
  Item {
    visible: view.prefs.lyricsVisible; width: parent.width
    height: view.timedLyrics ? 2 * lyrics.rowHeight + (lyrics.currentItem ? lyrics.currentItem.height : lyrics.rowHeight) : 44
    ListView {
      id: lyrics
      objectName: "timedLyrics"
      anchors.fill: parent; clip: true; interactive: false
      visible: view.timedLyrics
      model: view.hub.lyricLines
      currentIndex: view.hub.lyricIndex
      readonly property int rowHeight: 24
      // Anchor the active lyric at the top so both preview rows look ahead.
      highlightRangeMode: ListView.StrictlyEnforceRange
      preferredHighlightBegin: 0; preferredHighlightEnd: 0
      highlightMoveDuration: view.hub.motionEnabled ? Style.duration(180) : 0
      highlightMoveVelocity: -1
      onHighlightMoveDurationChanged: if (highlightMoveDuration === 0 && visible && currentIndex >= 0)
        positionViewAtIndex(currentIndex, ListView.SnapPosition)
      delegate: Caption {
        required property var modelData
        required property int index
        readonly property bool activeLyric: index === lyrics.currentIndex
        width: lyrics.width
        height: activeLyric ? Math.max(lyrics.rowHeight, Math.ceil(contentHeight)) : lyrics.rowHeight
        text: modelData[1] || view.hub.tr("lyricsIntro")
        color: activeLyric ? view.hub.ink : view.hub.mutedInk
        // Step down through the active line and two upcoming lyrics for a clear reading order.
        font.pixelSize: activeLyric ? 16 : index === lyrics.currentIndex + 1 ? 14 : 12
        font.bold: activeLyric
        verticalAlignment: Text.AlignVCenter
        wrapMode: activeLyric ? Text.Wrap : Text.NoWrap
        elide: activeLyric ? Text.ElideNone : Text.ElideRight
      }
    }
    Caption {
      objectName: "currentLyric"
      width: parent.width; anchors.verticalCenter: parent.verticalCenter
      visible: !view.timedLyrics
      text: view.hub.tr(!view.hub.player || !view.hub.player.positionSupported ? "lyricsTimingUnavailable" : view.hub.lyricStatus === "loading" ? "lyricsLoading" : "lyricsUnavailable")
      font.pixelSize: 14; font.bold: true; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
    }
  }
}
