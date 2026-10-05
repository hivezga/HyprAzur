import QtQuick
import QtQuick.Layouts
import qs.Commons

// Inline notice with an optional action button: "Log out to apply" etc.
Rectangle {
  id: root

  property string icon: "󰋼"
  property string text: ""
  property string actionText: ""
  property color tint: Theme.accent
  signal action()
  signal dismissed()

  implicitHeight: row.implicitHeight + 16
  radius: Theme.radius
  color: Theme.alpha(tint, 0.14)
  border.width: 1
  border.color: Theme.alpha(tint, 0.35)

  RowLayout {
    id: row
    anchors.fill: parent
    anchors.leftMargin: 12
    anchors.rightMargin: 8
    spacing: 10

    Glyph { text: root.icon; color: root.tint; size: Theme.fontLg }

    Text {
      Layout.fillWidth: true
      text: root.text
      wrapMode: Text.Wrap
      color: Theme.foreground
      font.family: Theme.fontFamilyUi
      font.pixelSize: Theme.fontSm + 1
    }

    Rectangle {
      visible: root.actionText !== ""
      implicitWidth: actionLabel.implicitWidth + 20
      implicitHeight: 26
      radius: Theme.radiusSm
      color: actionMouse.containsMouse ? Qt.lighter(root.tint, 1.1) : root.tint
      Text {
        id: actionLabel
        anchors.centerIn: parent
        text: root.actionText
        color: Theme.onAccent
        font.family: Theme.fontFamilyUi
        font.pixelSize: Theme.fontSm + 1
        font.weight: Font.DemiBold
      }
      MouseArea { id: actionMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.action() }
    }

    Glyph {
      text: "󰅖"
      size: Theme.fontMd
      color: Theme.foregroundDim
      MouseArea { anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor; onClicked: root.dismissed() }
    }
  }
}
