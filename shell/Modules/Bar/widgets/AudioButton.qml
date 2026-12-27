import QtQuick
import qs.Commons
import qs.Components
import qs.Services
import ".."

// Output volume: click for the sound panel, scroll to change, right-click to mute.
IconButton {
  id: root
  property var bar: null
  icon: Audio.icon(Audio.volume, Audio.muted)
  iconColor: Audio.muted ? Theme.red : Theme.foreground
  active: ShellState.panel === "audio"
  implicitWidth: (bar ? bar.inner : 28) + 2; implicitHeight: (bar ? bar.inner : 28)
  onClicked: ShellState.togglePanel("audio")
  onRightClicked: Audio.toggleMute()
  onScrolled: d => Audio.setVolume(Audio.volume + (d > 0 ? 0.05 : -0.05))
  BarTooltip {
    bar: root.bar
    title: Audio.muted ? "Muted" : "Volume " + Math.round(Audio.volume * 100) + "%"
    text: Markup.plain(Audio.nodeName(Audio.sink))
  }
}
