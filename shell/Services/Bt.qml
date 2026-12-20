pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Bluetooth

// Bluetooth status (BlueZ).
Singleton {
  id: root

  readonly property var adapter: Bluetooth.defaultAdapter
  readonly property bool available: adapter !== null
  readonly property bool enabled: available && adapter.enabled
  readonly property var devices: available ? adapter.devices.values.slice().sort((a, b) => (b.connected - a.connected) || (b.paired - a.paired) || a.name.localeCompare(b.name)) : []
  readonly property var connected: devices.filter(d => d.connected)

  readonly property string icon: !enabled ? "󰂲" : connected.length ? "󰂱" : "󰂯"

  // A glyph for the kind of device (BlueZ icon name: audio-headset, input-mouse, phone…).
  function deviceIcon(d) {
    const i = d ? d.icon || "" : ""
    return i.includes("headset") || i.includes("headphone") ? "󰋋" : i.includes("gaming") || i.includes("joystick") ? "󰊗"
         : i.includes("mouse") ? "󰍽" : i.includes("keyboard") ? "󰌌" : i.includes("phone") ? "󰏲" : i.includes("audio") ? "󰓃" : "󰂯"
  }

  function setEnabled(on) { if (available) adapter.enabled = on }
  function scan(on) { if (available) adapter.discovering = on }
}
