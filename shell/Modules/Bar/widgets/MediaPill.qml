import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.Commons
import qs.Components
import qs.Services
import ".."

// Now playing: click toggles play/pause, right-click skips, scroll changes track.
// Only shown while a player has something loaded; icon-only in a vertical bar.
HoverButton {
  id: root
  property var bar: null
  readonly property bool vertical: bar ? bar.vertical : false
  readonly property bool shown: Media.active && Media.title !== ""
  readonly property string label: Media.artist ? `${Media.title} · ${Media.artist}` : Media.title

  implicitWidth: vertical ? (bar ? bar.inner : 28) : row.implicitWidth + 20
  implicitHeight: (bar ? bar.inner : 28)
  onClicked: Media.toggle()
  onRightClicked: Media.next()
  onScrolled: d => d > 0 ? Media.previous() : Media.next()

  RowLayout {
    id: row
    anchors.centerIn: parent
    spacing: 8

    // The cover (when the player has one), with the play state on top.
    Item {
      implicitWidth: (root.bar ? root.bar.inner : 28) - 8
      implicitHeight: implicitWidth
      ClippingRectangle {
        anchors.fill: parent
        radius: width / 2
        visible: cover.status === Image.Ready
        color: "transparent"
        Image {
          id: cover
          anchors.fill: parent
          source: Media.art
          fillMode: Image.PreserveAspectCrop
          sourceSize.width: 48
          asynchronous: true
        }
        Rectangle { anchors.fill: parent; color: Theme.alpha(Theme.backgroundDarker, 0.45) }
      }
      Glyph {
        anchors.centerIn: parent
        text: Media.playing ? "󰏤" : "󰐊"
        size: cover.status === Image.Ready ? Theme.fontSm : Theme.fontMd
        color: cover.status === Image.Ready ? Theme.foreground : Theme.green
      }
    }
    StyledText {
      visible: !root.vertical
      Layout.maximumWidth: 260
      text: root.label
      font.pixelSize: Theme.fontSm
      color: Theme.foregroundDim
    }
  }
  BarTooltip { bar: root.bar; title: Media.title; text: (Media.artist ? Markup.plain(Media.artist) + "<br>" : "") + "Click: play/pause · right-click: next · scroll: skip" }
}
