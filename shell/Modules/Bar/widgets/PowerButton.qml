import QtQuick
import qs.Commons
import qs.Components
import qs.Services

// Power menu (lock, suspend, logout, reboot, shutdown).
IconButton {
  icon: "󰐥"
  iconColor: Theme.red
  active: ShellState.launcherOpen && ShellState.launcherMode === "power"
  implicitWidth: 30; implicitHeight: 28
  onClicked: ShellState.toggleLauncher("power")
}
