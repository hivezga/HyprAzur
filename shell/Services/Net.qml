pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Networking

// Network status (NetworkManager backend).
Singleton {
  id: root

  readonly property var devices: Networking.devices.values
  readonly property var wired: devices.find(d => d.type === DeviceType.Wired && d.connected)
    || devices.find(d => d.type === DeviceType.Wired) || null
  readonly property var wifi: devices.find(d => d.type === DeviceType.Wifi) || null

  // Stable order (connected, saved, then by name) so rows don't jump on every signal update.
  readonly property var wifiNetworks: wifi ? wifi.networks.values.filter(n => n.name).sort((a, b) => (b.connected - a.connected) || (b.known - a.known) || a.name.localeCompare(b.name)) : []
  readonly property var wifiActive: wifiNetworks.find(n => n.connected) || null

  readonly property bool wiredUp: wired !== null && wired.connected
  readonly property bool wifiUp: wifiActive !== null
  readonly property bool online: wiredUp || wifiUp
  readonly property bool wifiEnabled: Networking.wifiEnabled

  readonly property string label: wiredUp ? "Ethernet" : (wifiUp ? wifiActive.name : "Offline")

  readonly property string icon: {
    if (wiredUp) return "󰈀"
    if (wifiUp) {
      const s = wifiActive.signalStrength
      return s > 0.75 ? "󰤨" : s > 0.5 ? "󰤥" : s > 0.25 ? "󰤢" : "󰤟"
    }
    return Networking.wifiEnabled ? "󰤮" : "󰖪"
  }

  function setWifiEnabled(on) { Networking.wifiEnabled = on }
  function scan(on) { if (wifi) wifi.scannerEnabled = on }
}
