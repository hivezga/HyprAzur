import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Components

// A quick-settings tile: click toggles; the chevron (when there's more) opens details.
Rectangle {
  id: tile

  property string icon: ""
  property string title: ""
  property string subtitle: ""
  property bool on: false
  property bool hasDetail: false
  signal toggled()
  signal opened()

  Layout.fillWidth: true
  Layout.preferredWidth: 1
  implicitHeight: 58
  radius: Theme.radius + 4
  color: on ? Theme.alpha(Theme.accent, mainMouse.containsMouse ? 0.95 : 0.85)
            : mainMouse.containsMouse ? Theme.alpha(Theme.foreground, 0.11) : Theme.alpha(Theme.foreground, 0.065)
  Behavior on color { ColorAnimation { duration: Theme.anim; easing.type: Theme.easing } }
  scale: mainMouse.pressed ? 0.97 : 1
  Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Theme.easingEmphasized; easing.overshoot: Theme.overshoot } }

  readonly property color ink: on ? Theme.onAccent : Theme.foreground

  MouseArea {
    id: mainMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: tile.toggled()
  }

  RowLayout {
    anchors.fill: parent
    anchors.leftMargin: 10
    anchors.rightMargin: tile.hasDetail ? 4 : 12
    spacing: 10

    Rectangle {
      implicitWidth: 34
      implicitHeight: 34
      radius: 17
      color: tile.on ? Theme.alpha(Theme.onAccent, 0.14) : Theme.alpha(Theme.foreground, 0.08)
      Behavior on color { ColorAnimation { duration: Theme.anim } }
      Glyph { anchors.centerIn: parent; text: tile.icon; size: Theme.fontLg; color: tile.ink }
    }
    ColumnLayout {
      Layout.fillWidth: true
      spacing: 0
      StyledText { Layout.fillWidth: true; text: tile.title; font.pixelSize: Theme.fontSm + 1; font.weight: Font.DemiBold; color: tile.ink }
      StyledText {
        Layout.fillWidth: true
        visible: tile.subtitle !== ""
        text: tile.subtitle
        font.pixelSize: Theme.fontXs + 1
        color: tile.on ? Theme.alpha(Theme.onAccent, 0.75) : Theme.foregroundDim
      }
    }
    // More: opens the detail view.
    Rectangle {
      visible: tile.hasDetail
      implicitWidth: 30
      implicitHeight: 42
      radius: Theme.radius
      color: moreMouse.containsMouse ? (tile.on ? Theme.alpha(Theme.onAccent, 0.16) : Theme.alpha(Theme.foreground, 0.1)) : "transparent"
      Glyph { anchors.centerIn: parent; text: "󰅂"; size: Theme.fontMd; color: tile.ink }
      MouseArea { id: moreMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tile.opened() }
    }
  }
}
