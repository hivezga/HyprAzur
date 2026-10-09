import QtQuick
import qs.Commons
import qs.Components
import qs.Services
import ".."

// Caffeine: a full cup while the screen is kept awake. Click toggles (SUPER + CTRL + I).
IconButton {
  id: root
  property var bar: null
  icon: Caffeine.active ? "󰅶" : "󰛊"
  iconColor: Caffeine.active ? Theme.orange : Theme.foreground
  active: Caffeine.active
  activeColor: Theme.alpha(Theme.orange, 0.18)
  implicitWidth: (bar ? bar.inner : 28) + 2; implicitHeight: (bar ? bar.inner : 28)
  onClicked: Caffeine.toggle()
  BarTooltip { bar: root.bar; title: Caffeine.active ? "Caffeine on" : "Caffeine off"; text: Caffeine.active ? "The screen stays awake" : "Click to keep the screen awake" }
}
