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
  // Without a × for one that only goes when its cause does.
  property bool dismissible: true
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
      textFormat: Text.PlainText
      Layout.fillWidth: true
      text: root.text
      wrapMode: Text.Wrap
      color: Theme.foreground
      font.family: Theme.fontFamilyUi
      font.pixelSize: Theme.fontSm + 1
    }

    Rectangle {
      id: actionButton
      visible: root.actionText !== ""
      activeFocusOnTab: visible
      Keys.onSpacePressed: root.action()
      Keys.onReturnPressed: root.action()
      Keys.onEnterPressed: root.action()
      Accessible.role: Accessible.Button
      Accessible.name: root.actionText
      Accessible.focusable: true
      Accessible.onPressAction: root.action()
      implicitWidth: actionLabel.implicitWidth + 20
      implicitHeight: 26
      radius: Theme.radiusSm
      color: actionMouse.containsMouse ? Qt.lighter(root.tint, 1.1) : root.tint
      Text {
        textFormat: Text.PlainText
        id: actionLabel
        anchors.centerIn: parent
        text: root.actionText
        color: Theme.onAccent
        font.family: Theme.fontFamilyUi
        font.pixelSize: Theme.fontSm + 1
        font.weight: Font.DemiBold
      }
      MouseArea { id: actionMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.action() }
      FocusRing {}
    }

    Glyph {
      text: "󰅖"
      visible: root.dismissible
      size: Theme.fontMd
      color: Theme.foregroundDim
      activeFocusOnTab: visible
      Keys.onSpacePressed: root.dismissed()
      Keys.onReturnPressed: root.dismissed()
      Accessible.role: Accessible.Button
      Accessible.name: "Dismiss"
      Accessible.focusable: true
      Accessible.onPressAction: root.dismissed()
      FocusRing { radius: Theme.radiusSm }
      MouseArea { anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor; onClicked: root.dismissed() }
    }
  }
}
