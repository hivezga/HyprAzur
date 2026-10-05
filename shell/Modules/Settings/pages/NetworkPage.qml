import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Components
import qs.Services
import "../rows"
import qs.Modules.Panels

// Wi-Fi and wired networks (the Network panel, full size).
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  SettingsGroup {
    Item {
      readonly property bool isRow: true
      readonly property string anchor: "net.wifi"
      Layout.fillWidth: true
      implicitHeight: panel.implicitHeight + 32
      NetworkPanel {
        id: panel
        embedded: true
        anchors.fill: parent
        anchors.margins: 16
      }
    }
  }

  SettingsGroup {
    ButtonRow {
      anchor: "net.advanced"
      title: "Advanced network settings"
      subtitle: "IP addresses, DNS, VPN and hidden networks"
      buttonText: "Open"
      onPressed: Cli.sh(`command -v nm-connection-editor >/dev/null && exec app2unit -- nm-connection-editor || exec app2unit -- ${Config.launcher.terminal} -e nmtui`)
    }
  }
}
