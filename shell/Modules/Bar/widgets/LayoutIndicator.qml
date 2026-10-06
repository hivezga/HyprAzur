import QtQuick
import qs.Commons
import qs.Components
import qs.Services
import ".."

// Active keyboard layout (only with two or more); click switches to the next one.
HoverButton {
  id: root
  property var bar: null
  readonly property bool shown: KeyboardLayout.layouts.length > 1

  implicitWidth: Math.max(30, label.implicitWidth + 14)
  implicitHeight: 28
  onClicked: KeyboardLayout.next()
  onRightClicked: ShellState.openSettings("keyboard")

  StyledText {
    id: label
    anchors.centerIn: parent
    text: KeyboardLayout.code
    font.pixelSize: Theme.fontSm
    font.weight: Font.Bold
  }
  BarTooltip { bar: root.bar; title: KeyboardLayout.name; text: "Click: next layout · right-click: keyboard settings" }
}
