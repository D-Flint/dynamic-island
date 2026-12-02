// Shared singleton tracking the active Dynamic Island window so bar widgets know which screen hosts it.
pragma Singleton
import QtQuick

QtObject {
  // Reference to the live DisplayWindow instance; cleared on destruction.
  property QtObject islandWindow: null
  // Name of the screen currently hosting a visible island, or empty when hidden or unbound.
  readonly property string screenName: islandWindow && islandWindow.requestedVisible && islandWindow.screen
    ? islandWindow.screen.name : ""
}
