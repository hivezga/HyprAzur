import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Components
import qs.Services

// Footer button that opens the matching System Settings page.
HoverButton {
  id: root
  property string page: ""
  property string label: "Settings…"

  Layout.fillWidth: true
  implicitHeight: 34
  color: hovered ? Theme.surfaceHover : Theme.alpha(Theme.foreground, 0.05)
  onClicked: ShellState.openSettings(root.page)
  StyledText { anchors.centerIn: parent; text: "󰒓  " + root.label; font.pixelSize: Theme.fontSm }
}
