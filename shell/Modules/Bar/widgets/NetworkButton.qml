import QtQuick
import qs.Commons
import qs.Components
import qs.Services
import ".."

// Connection status; click for the network panel.
IconButton {
  id: root
  property var bar: null
  icon: Net.icon
  iconColor: Net.online ? Theme.foreground : Theme.red
  active: ShellState.panel === "network"
  implicitWidth: (bar ? bar.inner : 28) + 2; implicitHeight: (bar ? bar.inner : 28)
  onClicked: ShellState.togglePanel("network")
  BarTooltip { bar: root.bar; title: Net.label; text: Net.online ? "Connected" : "No connection" }
}
