import QtQuick
import QtQuick.Controls.Basic as C
import qs.Commons

// A small ⓘ that explains a setting: hover (or click) shows the text in a bubble.
// text may use simple rich text (<b>, <i>, <br>).
Item {
  id: root

  property string text: ""
  property string title: ""
  property real size: Theme.fontSm + 1

  implicitWidth: size + 6
  implicitHeight: size + 6
  visible: text !== ""

  readonly property bool hovered: hover.hovered || bubbleHover.hovered

  Glyph {
    anchors.centerIn: parent
    text: "󰋽"
    size: root.size
    color: root.hovered || tip.visible ? Theme.accent : Theme.iconMuted
  }

  HoverHandler { id: hover; cursorShape: Qt.WhatsThisCursor }
  TapHandler { onTapped: tip.visible ? tip.close() : tip.open() }

  // Open after a short hover; close a moment after the pointer leaves both the
  // icon and the bubble (so you can move onto the bubble to read it).
  onHoveredChanged: hovered ? openTimer.restart() : closeTimer.restart()
  Timer { id: openTimer; interval: 280; onTriggered: if (root.hovered) tip.open() }
  Timer { id: closeTimer; interval: 220; onTriggered: if (!root.hovered) tip.close() }

  C.Popup {
    id: tip
    x: -12
    y: root.height + 6
    margins: 10
    padding: 12
    width: Math.min(360, Math.max(body.implicitWidth, heading.implicitWidth) + 2 * padding)
    closePolicy: C.Popup.CloseOnEscape | C.Popup.CloseOnPressOutsideParent

    background: Rectangle {
      color: Theme.mix(Theme.backgroundLight, Theme.background, 0.25)
      radius: Theme.radius
      border.width: 1
      border.color: Theme.alpha(Theme.accent, 0.35)
      HoverHandler { id: bubbleHover }
    }

    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.animFast } }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: Theme.animFast } }

    contentItem: Column {
      spacing: 4
      Text {
        textFormat: Text.PlainText
        id: heading
        visible: root.title !== ""
        width: Math.min(implicitWidth, 336)
        text: root.title
        color: Theme.foreground
        wrapMode: Text.Wrap
        font.family: Theme.fontFamilyUi
        font.pixelSize: Theme.fontSm + 1
        font.weight: Font.DemiBold
      }
      Text {
        id: body
        width: Math.min(implicitWidth, 336)
        text: root.text
        color: Theme.foregroundDim
        wrapMode: Text.Wrap
        textFormat: Text.StyledText
        lineHeight: 1.15
        font.family: Theme.fontFamilyUi
        font.pixelSize: Theme.fontSm + 1
      }
    }
  }
}
