import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Components
import qs.Services
import "../rows"
import qs.Modules.Panels

// Bluetooth devices (the Bluetooth panel, full size). Scans while open.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  SettingsGroup {
    Item {
      readonly property bool isRow: true
      readonly property string anchor: "bt.power"
      Layout.fillWidth: true
      implicitHeight: panel.implicitHeight + 32
      BluetoothPanel {
        id: panel
        embedded: true
        anchors.fill: parent
        anchors.margins: 16
      }
    }
  }
}
