import QtQuick
import Quickshell
import qs.Commons

// Hover tooltip for a bar module. Fills its parent without taking clicks.
//   BarTooltip { bar: root.bar; title: "Steam"; text: "Online" }
Item {
  id: root

  property var bar: null
  property string title: ""
  property string text: ""
  property bool active: true

  anchors.fill: parent

  HoverHandler { id: hover }

  readonly property bool wanted: hover.hovered && active && (title !== "" || text !== "")
  onWantedChanged: wanted ? showTimer.restart() : (showTimer.stop(), popup.visible = false)
  Timer { id: showTimer; interval: 450; onTriggered: if (root.wanted && root.bar) popup.visible = true }

  BarPopup {
    id: popup
    bar: root.bar
    target: root
    implicitWidth: box.width
    implicitHeight: box.height

    Rectangle {
      id: box
      width: Math.min(360, col.implicitWidth + 20)
      height: col.implicitHeight + 14
      radius: Theme.radius
      color: Theme.surfaceStrong
      border.width: 1
      border.color: Theme.border

      Column {
        id: col
        x: 10
        y: 7
        width: box.width - 20
        spacing: 2
        Text {
          visible: root.title !== ""
          width: Math.min(implicitWidth, 340)
          text: root.title
          color: Theme.foreground
          wrapMode: Text.Wrap
          font.family: Theme.fontFamilyUi
          font.pixelSize: Theme.fontSm + 1
          font.weight: Font.DemiBold
        }
        Text {
          visible: root.text !== ""
          width: Math.min(implicitWidth, 340)
          text: root.text
          color: Theme.foregroundDim
          wrapMode: Text.Wrap
          textFormat: Text.StyledText
          font.family: Theme.fontFamilyUi
          font.pixelSize: Theme.fontSm
        }
      }
    }
  }
}
