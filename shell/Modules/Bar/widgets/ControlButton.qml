import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Components
import qs.Services
import ".."

// The control center's button: network, volume and Bluetooth at a glance
// (do not disturb shows on the notifications button). Click opens the control center, scroll changes the volume,
// right-click mutes.
HoverButton {
  id: root
  property var bar: null
  readonly property bool vertical: bar ? bar.vertical : false

  implicitWidth: vertical ? (bar ? bar.inner : 28) + 2 : grid.implicitWidth + 18
  implicitHeight: vertical ? grid.implicitHeight + 14 : (bar ? bar.inner : 28)
  radius: Math.min(width, height) / 2
  active: ["control", "audio", "network", "bluetooth", "power"].indexOf(ShellState.panel) >= 0
  onClicked: ShellState.togglePanel("control")
  onRightClicked: Audio.toggleMute()
  onScrolled: d => Audio.setVolume(Audio.volume + (d > 0 ? 0.05 : -0.05))

  GridLayout {
    id: grid
    anchors.centerIn: parent
    flow: root.vertical ? GridLayout.LeftToRight : GridLayout.TopToBottom
    columns: root.vertical ? 1 : -1
    rows: root.vertical ? -1 : 1
    columnSpacing: 10
    rowSpacing: 8
    Glyph { text: Net.icon; size: Theme.fontMd + 1; color: Net.online ? Theme.foreground : Theme.red }
    Glyph { text: Audio.icon(Audio.volume, Audio.muted); size: Theme.fontMd + 1; color: Audio.muted ? Theme.red : Theme.foreground }
    Glyph { visible: Bt.enabled; text: Bt.icon; size: Theme.fontMd + 1; color: Bt.connected.length ? Theme.blue : Theme.foreground }
  }
  BarTooltip {
    bar: root.bar
    active: !root.active
    title: "Control center"
    text: Markup.plain(Net.label) + " · " + (Audio.muted ? "muted" : "volume " + Math.round(Audio.volume * 100) + "%") + (Bt.connected.length ? " · " + Bt.connected.map(d => Markup.plain(d.name)).join(", ") : "")
  }
}
