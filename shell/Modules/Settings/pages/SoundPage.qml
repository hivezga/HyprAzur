import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Components
import qs.Services
import "../rows"
import qs.Modules.Panels

// Output/input devices and per-app volume (the Sound panel, full size).
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  SettingsGroup {
    Item {
      readonly property bool isRow: true
      readonly property string anchor: "sound.devices"
      Layout.fillWidth: true
      implicitHeight: panel.implicitHeight + 32
      AudioPanel {
        id: panel
        embedded: true
        anchors.fill: parent
        anchors.margins: 16
      }
    }
  }

  SettingsGroup {
    ButtonRow {
      title: "Advanced audio settings"
      subtitle: "Profiles, routing and per-device options"
      buttonText: "Open"
      onPressed: Cli.launch(["pavucontrol"])
    }
  }
}
