import QtQuick
import qs.Commons

// macOS-style settings icon: a glyph on a rounded square filled with a palette color.
Rectangle {
  id: root

  property string icon: ""
  property color tint: Theme.accent
  property real size: 26

  implicitWidth: size
  implicitHeight: size
  radius: Math.round(size * 0.26)
  gradient: Gradient {
    GradientStop { position: 0; color: Qt.lighter(root.tint, 1.12) }
    GradientStop { position: 1; color: Qt.darker(root.tint, 1.08) }
  }

  Glyph {
    anchors.centerIn: parent
    text: root.icon
    size: root.size * 0.58
    color: Theme.mode === "light" ? Theme.background : Theme.backgroundDarker
  }
}
