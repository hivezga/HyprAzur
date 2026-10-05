import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons

// Shell-side idle handling, an alternative to hypridle (System Settings >
// Lock Screen & Idle > "Handle idle in"; hypridle then keeps only the before-sleep lock).
Scope {
  id: root
  readonly property bool active: Config.idle.engine === "shell"

  IdleMonitor {
    enabled: root.active && Config.idle.lockAfter > 0
    timeout: Config.idle.lockAfter
    respectInhibitors: true
    onIsIdleChanged: if (isIdle) Quickshell.execDetached(["loginctl", "lock-session"])
  }
  IdleMonitor {
    enabled: root.active && Config.idle.screenOffAfter > 0
    timeout: Config.idle.screenOffAfter
    respectInhibitors: true
    onIsIdleChanged: Quickshell.execDetached(["hyprctl", "dispatch", isIdle ? 'hl.dsp.dpms({ action = "disable" })' : 'hl.dsp.dpms({ action = "enable" })'])
  }
}
