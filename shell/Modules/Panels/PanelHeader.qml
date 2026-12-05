import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Components

// Panel title row with an optional switch on the right.
RowLayout {
  id: root
  property string icon: ""
  property string title: ""
  property bool showSwitch: false
  property bool checked: false
  signal toggled(bool checked)

  Layout.fillWidth: true
  spacing: 10

  Glyph { text: root.icon; color: Theme.accent; size: 20 }
  StyledText {
    Layout.fillWidth: true
    text: root.title
    font.pixelSize: Theme.fontLg
    font.weight: Font.Bold
  }
  StyledSwitch {
    visible: root.showSwitch
    checked: root.checked
    accessibleName: root.title
    onToggled: c => root.toggled(c)
  }
}
