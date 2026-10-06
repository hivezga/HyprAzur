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
  active: ShellState.launcherOpen && ShellState.launcherMode === "power"
  implicitWidth: 30; implicitHeight: 28
  onClicked: ShellState.toggleLauncher("power")
  BarTooltip { bar: root.bar; title: "Power"; text: "Lock, sleep, log out, restart, shut down" }
}
