import QtQuick
import qs.Commons

// On/off switch. Emits toggled(checked) with the new state.
// Tab focuses it; Space, Enter or Return flip it.
Rectangle {
  id: root

  property bool checked: false
  // What screen readers call it (usually the row's title).
  property string accessibleName: ""
  signal toggled(bool checked)

  function toggle() { if (enabled) root.toggled(!root.checked) }

  activeFocusOnTab: enabled && visible
  Keys.onSpacePressed: toggle()
  Keys.onReturnPressed: toggle()
  Keys.onEnterPressed: toggle()
  Accessible.role: Accessible.CheckBox
  Accessible.name: accessibleName
  Accessible.checkable: true
  Accessible.checked: checked
  Accessible.focusable: true
  Accessible.onPressAction: toggle()
  Accessible.onToggleAction: toggle()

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
    onClicked: root.toggle()
  }
  FocusRing {}
}
