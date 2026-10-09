import QtQuick
import Quickshell.Widgets
import qs.Commons
import qs.Components
import qs.Services
import ".."

// HyprAzur menu button; its symbol, picture and color come from System Settings > Bar.
HoverButton {
  id: root
  property var bar: null
  readonly property var logo: Config.bar.logo || {}

  implicitWidth: bar && bar.vertical ? (bar ? bar.inner : 28) : (bar ? bar.inner : 28) + 6
  implicitHeight: (bar ? bar.inner : 28)
  active: ShellState.launcherOpen && ShellState.launcherMode === "menu"
  onClicked: ShellState.toggleLauncher("menu")
  onRightClicked: ShellState.toggleLauncher("apps")

  Glyph {
    anchors.centerIn: parent
    visible: !root.logo.image
    text: root.logo.icon || "\uF359"
    size: 18
    color: Theme[root.logo.color || "accent"] || Theme.accent
  }
  IconImage {
    anchors.centerIn: parent
    visible: !!root.logo.image
    implicitSize: 20
    source: root.logo.image ? "file://" + root.logo.image : ""
  }
  BarTooltip { bar: root.bar; title: "HyprAzur menu"; text: "Right-click: apps" }
}
