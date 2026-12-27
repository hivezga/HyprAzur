import QtQuick
import QtQuick.Layouts
import qs.Commons

// Compact push button. primary = filled accent; destructive = red text.
// Tab focuses it; Space, Enter or Return press it. `enabled: false` dims it.
Rectangle {
  id: root

  property string text: ""
  property string icon: ""
  property bool primary: false
  property bool destructive: false
  signal clicked()

  function activate() { if (enabled) root.clicked() }

  activeFocusOnTab: enabled && visible
  Keys.onSpacePressed: activate()
  Keys.onReturnPressed: activate()
  Keys.onEnterPressed: activate()
  Accessible.role: Accessible.Button
  Accessible.name: text
  Accessible.focusable: true
  Accessible.onPressAction: activate()

  implicitHeight: 28
  implicitWidth: row.implicitWidth + 24
  radius: Theme.radiusSm + 2
  opacity: enabled ? 1 : 0.45
  color: primary ? (mouse.pressed ? Qt.darker(Theme.accent, 1.15) : mouse.containsMouse ? Qt.lighter(Theme.accent, 1.08) : Theme.accent)
                 : (mouse.pressed ? Theme.surfacePressed : mouse.containsMouse ? Theme.alpha(Theme.foreground, 0.13) : Theme.alpha(Theme.foreground, 0.08))
  Behavior on color { ColorAnimation { duration: Theme.animFast } }

  RowLayout {
    id: row
    anchors.centerIn: parent
    spacing: 6
    Glyph {
      visible: root.icon !== ""
      text: root.icon
      size: Theme.fontMd
      color: label.color
    }
    Text {
      textFormat: Text.PlainText
      id: label
      text: root.text
      color: root.primary ? Theme.onAccent : root.destructive ? Theme.red : Theme.foreground
      font.family: Theme.fontFamilyUi
      font.pixelSize: Theme.fontSm + 1
      font.weight: root.primary ? Font.DemiBold : Font.Medium
    }
  }

  // Item.enabled turns this off too when the button is disabled.
  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.clicked()
  }
  FocusRing {}
}
