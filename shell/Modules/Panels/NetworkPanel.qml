import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Networking
import qs.Commons
import qs.Components
import qs.Services

// Wired status, Wi-Fi toggle, network list with password prompt.
ColumnLayout {
  // True inside System Settings (hides the "Settings…" link).
  property bool embedded: false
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
    StyledSwitch { accessibleName: "Wi-Fi"; checked: Net.wifiEnabled; onToggled: c => Net.setWifiEnabled(c) }
  }

  // Rows only; the password field lives outside the Repeater, because scan
  // updates rebuild delegates and would wipe a half-typed password.
  Repeater {
    model: Net.wifiEnabled ? Net.wifiNetworks.slice(0, 12) : []

    DeviceRow {
      id: entry
      required property var modelData
      readonly property bool secured: modelData.security !== WifiSecurityType.Open && modelData.security !== WifiSecurityType.Owe

      icon: modelData.signalStrength > 0.66 ? "󰤨" : modelData.signalStrength > 0.33 ? "󰤥" : "󰤟"
      label: modelData.name
      sublabel: modelData.connected ? "Connected" : modelData.known ? "Saved" : (secured ? "Secured" : "Open")
      trailing: secured ? "󰌾" : ""
      current: modelData.connected || root.pending === modelData
      onClicked: {
        if (modelData.connected) modelData.disconnect()
        else if (modelData.known || !secured) modelData.connect()
        else root.pending = modelData
      }
    }
  }

  SearchField {
    id: psk
    Layout.fillWidth: true
    visible: root.pending !== null
    icon: "󰌾"
    placeholder: root.pending ? "Password for " + root.pending.name : ""
    input.echoMode: TextInput.Password
    onVisibleChanged: if (visible) input.forceActiveFocus()
    input.Keys.onEscapePressed: { input.text = ""; root.pending = null }
    input.onAccepted: {
      if (root.pending) root.pending.connectWithPsk(input.text)
      input.text = ""
      root.pending = null
    }
  }

  SettingsLink { visible: !root.embedded; page: "network"; label: "Network Settings…" }
}
