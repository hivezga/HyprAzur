import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Networking
import qs.Commons
import qs.Components
import qs.Services

// Wired status, Wi-Fi toggle, network list with password prompt.
ColumnLayout {
  id: root
  spacing: Theme.pad

  property var pending: null   // network waiting for a password

  Component.onCompleted: Net.scan(true)
  Component.onDestruction: Net.scan(false)

  PanelHeader { icon: Net.icon; title: "Network" }

  DeviceRow {
    visible: Net.wired !== null
    icon: "󰈀"
    label: "Ethernet"
    sublabel: Net.wiredUp ? "Connected" : "Cable unplugged"
    current: Net.wiredUp
  }

  RowLayout {
    Layout.fillWidth: true
    visible: Net.wifi !== null
    SectionLabel { Layout.fillWidth: true; text: "Wi-Fi" }
    StyledSwitch { checked: Net.wifiEnabled; onToggled: c => Net.setWifiEnabled(c) }
  }

  Repeater {
    model: Net.wifiEnabled ? Net.wifiNetworks.slice(0, 12) : []

    ColumnLayout {
      id: entry
      required property var modelData
      Layout.fillWidth: true
      spacing: 4

      readonly property bool secured: modelData.security !== WifiSecurityType.Open && modelData.security !== WifiSecurityType.Owe

      DeviceRow {
        icon: entry.modelData.signalStrength > 0.66 ? "󰤨" : entry.modelData.signalStrength > 0.33 ? "󰤥" : "󰤟"
        label: entry.modelData.name
        sublabel: entry.modelData.connected ? "Connected" : entry.modelData.known ? "Saved" : (entry.secured ? "Secured" : "Open")
        trailing: entry.secured ? "󰌾" : ""
        current: entry.modelData.connected
        onClicked: {
          if (entry.modelData.connected) entry.modelData.disconnect()
          else if (entry.modelData.known || !entry.secured) entry.modelData.connect()
          else root.pending = entry.modelData
        }
      }

      SearchField {
        Layout.fillWidth: true
        visible: root.pending === entry.modelData
        icon: "󰌾"
        placeholder: "Password for " + entry.modelData.name
        input.echoMode: TextInput.Password
        onVisibleChanged: if (visible) input.forceActiveFocus()
        input.onAccepted: {
          entry.modelData.connectWithPsk(input.text)
          input.text = ""
          root.pending = null
        }
      }
    }
  }

  HoverButton {
    Layout.fillWidth: true
    implicitHeight: 34
    color: hovered ? Theme.surfaceHover : Theme.alpha(Theme.foreground, 0.05)
    onClicked: { ShellState.panel = ""; Cli.launch([Config.launcher.terminal, "-e", "nmtui"]) }
    StyledText { anchors.centerIn: parent; text: "󰒓  Advanced settings"; font.pixelSize: Theme.fontSm }
  }
}
