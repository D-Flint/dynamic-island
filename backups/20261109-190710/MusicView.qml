import QtQuick
import Quickshell.Services.Mpris
import qs.Commons
import "MusicModel.js" as Music

Column {
  id: view
  required property var hub
  spacing: 6
  property color accent: "#FB7185"
  component Caption: Text {
    textFormat: Text.PlainText; font.family: Style.font.family
    font.pixelSize: 12; color: view.hub.ink
  }
  Row {
    width: parent.width; spacing: 18
    Rectangle {
      width: Math.min(120, view.width * 0.34); height: width; radius: 16
      color: "#1B1C23"; clip: true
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
  Column {
    width: parent.width; spacing: 0
    Item {
      objectName: "seek"
      width: parent.width; height: 24
      activeFocusOnTab: enabled; enabled: view.hub.hasMediaProgress && !!view.hub.player && view.hub.player.canSeek
      Accessible.role: Accessible.Slider; Accessible.name: view.hub.tr("seek")
      Keys.onLeftPressed: view.hub.player.seek(-5)
      Keys.onRightPressed: view.hub.player.seek(5)
      Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 5; radius: 3; color: "#2C2D35"
        Rectangle { width: parent.width * (view.hub.hasMediaProgress ? Math.max(0, Math.min(1, view.hub.mediaPosition / view.hub.mediaLength)) : 0); height: parent.height; radius: 3; color: view.accent }
      }
      Rectangle { anchors.fill: parent; radius: 5; color: "transparent"; border.width: parent.activeFocus ? 1 : 0; border.color: view.accent }
      MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: function(mouse) {
        var position = Music.seekPosition(mouse.x / width, view.hub.mediaLength)
        if (position !== null) view.hub.player.position = position
      } }
    }
    Row {
      width: parent.width
      Caption { width: parent.width / 2; text: view.hub.hasMediaProgress ? view.hub.formatTime(view.hub.mediaPosition) : "—"; color: view.hub.mutedInk; font.pixelSize: 10; font.features: { "tnum": 1 } }
      Caption { width: parent.width / 2; horizontalAlignment: Text.AlignRight; text: view.hub.hasMediaProgress ? view.hub.formatTime(view.hub.mediaLength) : "—"; color: view.hub.mutedInk; font.pixelSize: 10; font.features: { "tnum": 1 } }
    }
  }
  Row {
    anchors.horizontalCenter: parent.horizontalCenter; spacing: 10
    IslandButton { objectName: "shuffle"; hub: view.hub; text: "󰒟"; accessibleName: hub.tr("shuffle"); visible: !!hub.player && hub.player.shuffleSupported; enabled: !!hub.player && hub.player.canControl; selected: !!hub.player && hub.player.shuffle; accent: view.accent; onClicked: hub.player.shuffle = !hub.player.shuffle }
    IslandButton { objectName: "previous"; hub: view.hub; text: "󰒮"; accessibleName: hub.tr("previous"); enabled: !!hub.player && hub.player.canGoPrevious; onClicked: hub.player.previous() }
    IslandButton { objectName: "playPause"; hub: view.hub; width: 58; height: 40; text: hub.playing ? "󰏤" : "󰐊"; accessibleName: hub.tr(hub.playing ? "pause" : "play"); primary: true; accent: view.accent; enabled: !!hub.player && hub.player.canTogglePlaying; onClicked: hub.player.togglePlaying() }
    IslandButton { objectName: "next"; hub: view.hub; text: "󰒭"; accessibleName: hub.tr("next"); enabled: !!hub.player && hub.player.canGoNext; onClicked: hub.player.next() }
    IslandButton { objectName: "repeat"; hub: view.hub; text: hub.player && hub.player.loopState === MprisLoopState.Track ? "󰑘" : "󰑖"; accessibleName: hub.tr(!hub.player || hub.player.loopState === MprisLoopState.None ? "repeatOff" : hub.player.loopState === MprisLoopState.Playlist ? "repeatPlaylist" : "repeatTrack"); visible: !!hub.player && hub.player.loopSupported; enabled: !!hub.player && hub.player.canControl; selected: !!hub.player && hub.player.loopState !== MprisLoopState.None; accent: view.accent; onClicked: hub.player.loopState = hub.player.loopState === MprisLoopState.None ? MprisLoopState.Playlist : hub.player.loopState === MprisLoopState.Playlist ? MprisLoopState.Track : MprisLoopState.None }
  }
  Row {
    width: parent.width
    Caption { width: parent.width - 100; anchors.verticalCenter: parent.verticalCenter; text: view.hub.tr("syncedLyrics"); color: view.hub.mutedInk; font.pixelSize: 11 }
    IslandButton { objectName: "lyricsToggle"; hub: view.hub; width: 100; height: 28; text: hub.tr(hub.lyricsVisible ? "hideLyrics" : "showLyrics"); selected: hub.lyricsVisible; accent: view.accent; onClicked: { hub.lyricsVisible = !hub.lyricsVisible; if (hub.preferencesReady) hub.savePreferences() } }
  }
  Column {
    visible: view.hub.lyricsVisible; width: parent.width; spacing: 0
    Caption { width: parent.width; text: view.hub.lyricIndex > 0 ? view.hub.lyricLines[view.hub.lyricIndex - 1][1] : ""; color: view.hub.mutedInk; font.pixelSize: 11; elide: Text.ElideRight; height: 16 }
    Caption { objectName: "currentLyric"; width: parent.width; text: view.hub.lyricLine || view.hub.tr(view.hub.lyricStatus === "loading" ? "lyricsLoading" : view.hub.lyricStatus === "ready" ? "lyricsIntro" : "lyricsUnavailable"); font.pixelSize: 14; font.bold: true; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; height: Math.min(36, implicitHeight) }
    Caption { width: parent.width; text: view.hub.lyricIndex >= 0 && view.hub.lyricIndex + 1 < view.hub.lyricLines.length ? view.hub.lyricLines[view.hub.lyricIndex + 1][1] : ""; color: view.hub.mutedInk; font.pixelSize: 11; elide: Text.ElideRight; height: 16 }
  }
}
