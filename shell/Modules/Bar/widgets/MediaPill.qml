import QtQuick
import QtQuick.Layouts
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

    Glyph {
      text: Media.playing ? "󰏤" : "󰐊"
      size: Theme.fontMd
      color: Theme.green
    }
    StyledText {
      visible: !root.vertical
      Layout.maximumWidth: 260
      text: root.label
      font.pixelSize: Theme.fontSm
      color: Theme.foregroundDim
    }
  }
  BarTooltip { bar: root.bar; title: Media.title; text: (Media.artist ? Media.artist + "<br>" : "") + "Click: play/pause · right-click: next · scroll: skip" }
}
