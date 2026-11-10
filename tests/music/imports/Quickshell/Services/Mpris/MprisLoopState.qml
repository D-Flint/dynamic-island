pragma Singleton
import QtQuick
QtObject {
  // Matches the installed Quickshell enum; the service plugin is executable-only.
  enum State { None, Track, Playlist }
}
