import QtQuick
import qs.Commons
import qs.Components
import qs.Services
import ".."

// Power menu (lock, suspend, logout, reboot, shutdown).
IconButton {
  id: root
  property var bar: null
  icon: "󰐥"
  iconColor: Theme.red
  active: ShellState.sessionOpen
  implicitWidth: (bar ? bar.inner : 28) + 2; implicitHeight: (bar ? bar.inner : 28)
  onClicked: ShellState.openSession()
  BarTooltip { bar: root.bar; title: "Power"; text: "Lock, sleep, log out, restart, shut down" }
}
