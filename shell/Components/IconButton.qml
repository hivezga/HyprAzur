import QtQuick
import qs.Commons

// Round button holding a single glyph.
HoverButton {
  id: root
  property string icon: ""
  property real iconSize: Theme.fontLg
  property color iconColor: active ? Theme.accent : Theme.foreground

  implicitWidth: 34
  implicitHeight: 34
  radius: width / 2

  Glyph {
    anchors.centerIn: parent
    text: root.icon
    size: root.iconSize
    color: root.iconColor
  }
}
