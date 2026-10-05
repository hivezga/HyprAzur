import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Components
import qs.Services

// Now playing: click toggles play/pause, scroll skips tracks.
HoverButton {
  id: root
  visible: Media.active && Media.title !== ""
  implicitWidth: visible ? row.implicitWidth + 20 : 0
  implicitHeight: 28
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
      Layout.maximumWidth: 260
      text: Media.artist ? `${Media.title} · ${Media.artist}` : Media.title
      font.pixelSize: Theme.fontSm
      color: Theme.foregroundDim
    }
  }
}
