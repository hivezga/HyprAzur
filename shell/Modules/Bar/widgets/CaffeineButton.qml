import QtQuick
import qs.Commons
import qs.Components
import qs.Services

// Caffeine: a full cup while the screen is kept awake. Click toggles (SUPER + CTRL + I).
IconButton {
  icon: Caffeine.active ? "󰅶" : "󰛊"
  iconColor: Caffeine.active ? Theme.orange : Theme.foreground
  active: Caffeine.active
  activeColor: Theme.alpha(Theme.orange, 0.18)
  implicitWidth: 30; implicitHeight: 28
  onClicked: Caffeine.toggle()
}
