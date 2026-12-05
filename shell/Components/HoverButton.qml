import QtQuick
import Quickshell
import qs.Commons
import qs.Services

// Clickable area with hover/press feedback. Put content inside.
// Tab focuses it; Space, Enter or Return then click it.
Rectangle {
  id: root

  property bool active: false
  property color activeColor: Theme.alpha(Theme.accent, 0.18)
  // What screen readers call it (set it on icon-only buttons).
  property string accessibleName: ""
  readonly property bool hovered: mouse.containsMouse
  signal clicked(var mouse)
  signal rightClicked()
  signal scrolled(real delta)

  // A click from the keyboard: the same as a left click in the middle.
  function activate() {
    root.click({ button: Qt.LeftButton, buttons: Qt.LeftButton, modifiers: Qt.NoModifier, x: width / 2, y: height / 2, accepted: true })
  }
  function click(m) {
    // Panels opened by this click grow out of this button.
    ShellState.clickOrigin = root
    ShellState.clickScreen = root.QsWindow.window ? root.QsWindow.window.screen : null
    ShellState.clickOriginAt = Date.now()
    m.button === Qt.RightButton ? root.rightClicked() : root.clicked(m)
  }

  activeFocusOnTab: enabled && visible
  Keys.onSpacePressed: activate()
  Keys.onReturnPressed: activate()
  Keys.onEnterPressed: activate()
  Accessible.role: Accessible.Button
  Accessible.name: accessibleName
  Accessible.focusable: true
  Accessible.onPressAction: activate()

  radius: Theme.radius
  // Set `color` freely (a tinted base): hover and press feedback is a layer on top of it.
  color: active ? activeColor : "transparent"
  Behavior on color { ColorAnimation { duration: Theme.animFast } }
  Rectangle {
    anchors.fill: parent
    radius: root.radius
    color: mouse.pressed ? Theme.surfacePressed : root.hovered ? Theme.surfaceHover : "transparent"
    Behavior on color { ColorAnimation { duration: Theme.animFast } }
  }
  // A small give when pressed, settling back on release.
  scale: mouse.pressed ? 0.95 : 1
  Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Theme.easingEmphasized; easing.overshoot: Theme.overshoot } }

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
    cursorShape: Qt.PointingHandCursor
    onClicked: m => root.click(m)
    // One scrolled() per notch, ±120 like a mouse wheel click.
    onWheel: w => { const n = notches.take(w.angleDelta.y); for (let i = 0; i < Math.abs(n); i++) root.scrolled(n > 0 ? 120 : -120) }
  }
  WheelSteps { id: notches }
  FocusRing {}
}
