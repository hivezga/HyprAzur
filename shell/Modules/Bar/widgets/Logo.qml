import QtQuick
import qs.Commons
import qs.Components
import qs.Services

// HyprAzur menu button.
HoverButton {
  implicitWidth: 34
  implicitHeight: 28
  active: ShellState.launcherOpen && ShellState.launcherMode === "menu"
  onClicked: ShellState.toggleLauncher("menu")
  onRightClicked: ShellState.toggleLauncher("apps")

  Glyph {
    anchors.centerIn: parent
    text: ""
    size: 18
    color: Theme.accent
  }
}
