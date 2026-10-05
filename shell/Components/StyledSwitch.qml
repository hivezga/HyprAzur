import QtQuick
import qs.Commons

// On/off switch. Emits toggled(checked) with the new state.
Rectangle {
  id: root

  property bool checked: false
  signal toggled(bool checked)

  implicitWidth: 40
  implicitHeight: 22
  radius: height / 2
  color: checked ? Theme.accent : Theme.alpha(Theme.foreground, 0.16)
  Behavior on color { ColorAnimation { duration: Theme.anim } }

  Rectangle {
    width: 16
    height: 16
    radius: 8
    y: 3
    x: root.checked ? root.width - width - 3 : 3
    color: root.checked ? Theme.onAccent : Theme.foreground
    Behavior on x { NumberAnimation { duration: Theme.anim; easing.type: Theme.easing } }
  }

  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: root.toggled(!root.checked)
  }
}
