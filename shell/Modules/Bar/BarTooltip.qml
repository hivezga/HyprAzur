import QtQuick
import Quickshell
import qs.Commons
import qs.Components

// Hover tooltip for a bar module. Fills its parent without taking clicks.
//   BarTooltip { bar: root.bar; title: "Steam"; text: "Online" }
// `text` may use simple markup (<b>, <i>, <br>): anything from outside in it goes through
// Markup.plain() first. `title` is plain.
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
  OverlayLifecycle { id: lifecycle; open: root.open }
  readonly property bool closing: lifecycle.closing
  onWantedChanged: {
    if (wanted) showTimer.restart()
    else { showTimer.stop(); open = false }
  }
  Timer { id: showTimer; interval: 450; onTriggered: if (root.wanted && root.bar) root.open = true }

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
            textFormat: Text.PlainText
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
