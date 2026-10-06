import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.Commons
import qs.Components

// One app in the launcher's grid (shown before you type): big icon, name below.
Item {
  id: tile

  required property var modelData
  required property int index
  property bool selected: false
  readonly property bool hovered: mouse.containsMouse
  signal clicked()

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: tile.clicked()
  }

  Rectangle {
    anchors.fill: parent
    anchors.margins: 4
    radius: Theme.radius + 4
    color: tile.selected ? Theme.alpha(Theme.accent, 0.16) : tile.hovered ? Theme.surfaceHover : "transparent"
    border.width: tile.selected ? 1 : 0
    border.color: Theme.alpha(Theme.accent, 0.5)
    Behavior on color { ColorAnimation { duration: Theme.animFast } }

    ColumnLayout {
      anchors.fill: parent
      anchors.margins: 8
      spacing: 6

      IconImage {
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: 4
        implicitSize: 52
        source: tile.modelData.image || ""
        asynchronous: true
        scale: mouse.pressed ? 0.92 : tile.selected ? 1.08 : 1
        Behavior on scale { NumberAnimation { duration: Theme.anim; easing.type: Theme.easingEmphasized; easing.overshoot: Theme.overshoot } }
      }
      StyledText {
        Layout.fillWidth: true
        Layout.fillHeight: true
        text: tile.modelData.title
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignTop
        wrapMode: Text.Wrap
        maximumLineCount: 2
        font.pixelSize: Theme.fontSm + 1
        font.weight: tile.selected ? Font.DemiBold : Font.Normal
        color: tile.selected ? Theme.foreground : Theme.foregroundDim
      }
    }
  }
}
