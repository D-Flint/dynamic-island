// Test stub exposing the Quickshell MprisLoopState enum values for music unit tests.
pragma Singleton
import QtQuick
QtObject {
  // Matches the installed Quickshell enum; the service plugin is executable-only.
  enum State { None, Track, Playlist }
}
