import QtQuick
import qs.Commons

// Single-line search input with an icon and placeholder.
Rectangle {
  id: root

  property alias text: input.text
  property alias input: input
  property string placeholder: "Search…"
  property string icon: ""

  implicitHeight: 46
  radius: Theme.radius
  color: Theme.alpha(Theme.backgroundDarker, 0.6)
  border.width: 1
  border.color: input.activeFocus ? Theme.borderStrong : Theme.border

  Glyph {
    id: glyph
    anchors.left: parent.left
    anchors.leftMargin: 14
    anchors.verticalCenter: parent.verticalCenter
    text: root.icon
    color: Theme.accent
  }

  TextInput {
    id: input
    anchors.left: glyph.right
    anchors.leftMargin: 12
    anchors.right: parent.right
    anchors.rightMargin: 14
    anchors.verticalCenter: parent.verticalCenter
    color: Theme.foreground
    selectionColor: Theme.selection
    selectedTextColor: Theme.foreground
    font.family: Theme.fontFamilyUi
    font.pixelSize: Theme.fontLg
    clip: true

    StyledText {
      anchors.fill: parent
      text: root.placeholder
      color: Theme.foregroundDim
      font.pixelSize: Theme.fontLg
      visible: !input.text && !input.preeditText
    }
  }
}
