import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.Commons
import qs.Components

// One tile in the launcher grid: preview image, name, optional color swatches.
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
    anchors.margins: 6
    radius: Theme.radius + 2
    color: tile.selected ? Theme.alpha(Theme.accent, 0.14) : tile.hovered ? Theme.surfaceHover : "transparent"
    border.width: tile.selected ? 2 : tile.modelData.current ? 1 : 0
    border.color: tile.selected ? Theme.accent : Theme.alpha(Theme.green, 0.6)
    Behavior on color { ColorAnimation { duration: Theme.animFast } }

    ColumnLayout {
      anchors.fill: parent
      anchors.margins: 6
      spacing: 6

      ClippingRectangle {
        Layout.fillWidth: true
        Layout.fillHeight: true
        radius: Theme.radius
        color: Theme.backgroundDarker

        Image {
          anchors.fill: parent
          source: tile.modelData.image ? "file://" + tile.modelData.image : ""
          sourceSize.width: 420
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
          cache: true
          scale: tile.selected ? 1.04 : 1
          Behavior on scale { NumberAnimation { duration: Theme.anim; easing.type: Theme.easing } }
        }

        // "Current" badge.
        Rectangle {
          visible: !!tile.modelData.current
          anchors.top: parent.top
          anchors.right: parent.right
          anchors.margins: 6
          width: 22
          height: 22
          radius: 11
          color: Theme.green
          Glyph { anchors.centerIn: parent; text: "󰄬"; size: 13; color: Theme.onAccent }
        }
      }

      RowLayout {
        Layout.fillWidth: true
        spacing: 6
        StyledText {
          Layout.fillWidth: true
          text: tile.modelData.title
          font.pixelSize: Theme.fontSm
          font.weight: tile.selected ? Font.DemiBold : Font.Normal
          color: tile.selected ? Theme.accent : Theme.foreground
        }
        Row {
          spacing: 2
          visible: !!tile.modelData.swatches
          Repeater {
            model: tile.modelData.swatches || []
            Rectangle {
              required property var modelData
              width: 9
              height: 9
              radius: 5
              color: modelData
              border.width: 1
              border.color: Theme.alpha("#000000", 0.25)
            }
          }
        }
      }
    }
  }
}
