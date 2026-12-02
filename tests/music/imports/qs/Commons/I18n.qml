// Test stub replacing qs.Commons.I18n with a fixed en_US locale and identity number formatter.
pragma Singleton
import QtQuick
QtObject {
  readonly property string formatLocale: "en_US"
  function formatNumber(value) { return String(value) }
}
