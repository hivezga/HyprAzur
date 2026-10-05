import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Components
import qs.Services

// Audio, network and Bluetooth status; each opens its panel.
RowLayout {
  spacing: 2

  IconButton {
    icon: Audio.icon(Audio.volume, Audio.muted)
    iconColor: Audio.muted ? Theme.red : Theme.foreground
    active: ShellState.panel === "audio"
    implicitWidth: 30; implicitHeight: 28
    onClicked: ShellState.togglePanel("audio")
    onRightClicked: Audio.toggleMute()
    onScrolled: d => Audio.setVolume(Audio.volume + (d > 0 ? 0.05 : -0.05))
  }

  IconButton {
    icon: Net.icon
    iconColor: Net.online ? Theme.foreground : Theme.red
    active: ShellState.panel === "network"
    implicitWidth: 30; implicitHeight: 28
    onClicked: ShellState.togglePanel("network")
  }

  IconButton {
    visible: Bt.available
    icon: Bt.icon
    iconColor: Bt.connected.length ? Theme.blue : Theme.foreground
    active: ShellState.panel === "bluetooth"
    implicitWidth: 30; implicitHeight: 28
    onClicked: ShellState.togglePanel("bluetooth")
  }
}
