pragma Singleton
import QtQuick
QtObject {
  readonly property string formatLocale: "en_US"
  function formatNumber(value) { return String(value) }
}
