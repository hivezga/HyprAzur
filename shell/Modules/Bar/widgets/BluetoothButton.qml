import QtQuick
import qs.Commons
import qs.Components
import qs.Services
import ".."

// Bluetooth status; click for the Bluetooth panel. Hidden without an adapter.
IconButton {
  id: root
  property var bar: null
  readonly property bool shown: Bt.available
  icon: Bt.icon
  iconColor: Bt.connected.length ? Theme.blue : Theme.foreground
  active: ShellState.panel === "bluetooth"
  implicitWidth: (bar ? bar.inner : 28) + 2; implicitHeight: (bar ? bar.inner : 28)
  onClicked: ShellState.togglePanel("bluetooth")
  BarTooltip {
    bar: root.bar
    title: !Bt.enabled ? "Bluetooth off" : Bt.connected.length ? "Bluetooth" : "Bluetooth on"
    text: Bt.connected.map(d => Markup.plain(d.name)).join("<br>")
  }
}
