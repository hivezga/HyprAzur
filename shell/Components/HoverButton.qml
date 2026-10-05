import QtQuick
import qs.Commons

// Clickable area with hover/press feedback. Put content inside.
Rectangle {
  id: root

  property bool active: false
  property color activeColor: Theme.alpha(Theme.accent, 0.18)
  readonly property bool hovered: mouse.containsMouse
  signal clicked(var mouse)
  signal rightClicked()
  signal scrolled(real delta)

  radius: Theme.radius
  color: active ? activeColor : mouse.pressed ? Theme.surfacePressed : hovered ? Theme.surfaceHover : "transparent"
  Behavior on color { ColorAnimation { duration: Theme.animFast } }

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
    cursorShape: Qt.PointingHandCursor
    onClicked: m => m.button === Qt.RightButton ? root.rightClicked() : root.clicked(m)
    onWheel: w => root.scrolled(w.angleDelta.y)
  }
}
