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
  // The popup window exists only while shown (one per module per bar would otherwise
  // sit in memory all the time), and fades out before it goes.
  property bool open: false
  property bool closing: false
  onWantedChanged: {
    if (wanted) showTimer.restart()
    else { showTimer.stop(); if (open) { open = false; closing = true; closeTimer.restart() } }
  }
  Timer { id: showTimer; interval: 450; onTriggered: if (root.wanted && root.bar) { root.closing = false; root.open = true } }
  Timer { id: closeTimer; interval: Theme.animExit + 20; onTriggered: root.closing = false }

  LazyLoader {
    active: root.open || root.closing

    BarPopup {
      id: popup
      visible: true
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
        opacity: 0
        Component.onCompleted: opacity = Qt.binding(() => root.open ? 1 : 0)
        Behavior on opacity { NumberAnimation { duration: root.open ? Theme.animFast : Theme.animExit; easing.type: root.open ? Theme.easing : Theme.easingExit } }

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
}
