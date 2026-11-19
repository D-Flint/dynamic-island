pragma Singleton
import QtQuick

QtObject {
  property QtObject islandWindow: null
  readonly property string screenName: islandWindow && islandWindow.requestedVisible && islandWindow.screen
    ? islandWindow.screen.name : ""
}
