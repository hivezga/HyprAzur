import QtQuick
import qs.Commons

// Single-line text input. Emits committed(text) on Enter or when focus leaves.
Rectangle {
  id: root

  property alias text: input.text
  property alias input: input
  property string placeholder: ""
  property bool mono: false
  signal committed(string text)

  implicitHeight: 30
  implicitWidth: 220
  radius: Theme.radiusSm + 2
  color: Theme.alpha(Theme.backgroundDarker, 0.55)
  border.width: 1
  border.color: input.activeFocus ? Theme.borderStrong : Theme.border
  Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

  TextInput {
    id: input
    anchors.fill: parent
    anchors.leftMargin: 10
    anchors.rightMargin: 10
    verticalAlignment: TextInput.AlignVCenter
    color: Theme.foreground
    selectionColor: Theme.selection
    selectedTextColor: Theme.foreground
    font.family: root.mono ? Theme.fontFamily : Theme.fontFamilyUi
    font.pixelSize: Theme.fontSm + 1
    clip: true
    selectByMouse: true
    onAccepted: { root.committed(text); focus = false }
    onActiveFocusChanged: if (!activeFocus) root.committed(text)
    Keys.onEscapePressed: focus = false

    Text {
      textFormat: Text.PlainText
      anchors.fill: parent
      verticalAlignment: Text.AlignVCenter
      text: root.placeholder
      color: Theme.textMuted
      font: input.font
      visible: !input.text && !input.preeditText
    }
  }
}
