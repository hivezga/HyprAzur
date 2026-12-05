import QtQuick
import qs.Commons

// Keyboard focus outline for a control: drop one inside it. Shows only while the
// control has active focus, which these controls get from Tab (clicks don't focus them).
Rectangle {
  property Item control: parent
  anchors.fill: control
  anchors.margins: -3
  radius: (control && control.radius !== undefined ? control.radius : Theme.radius) + 3
  color: "transparent"
  border.width: 2
  border.color: Theme.accent
  visible: !!control && control.activeFocus
  z: 100
}
