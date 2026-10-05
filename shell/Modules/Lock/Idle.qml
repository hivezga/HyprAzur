import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons

// Shell-side idle handling, an alternative to hypridle (off by default:
// set "idle": { "enabled": true } in ~/.config/hyprazur/shell.json and stop hypridle).
Scope {
  IdleMonitor {
    enabled: Config.idle.enabled
    timeout: Config.idle.lockAfter
    respectInhibitors: true
    onIsIdleChanged: if (isIdle) Quickshell.execDetached(["loginctl", "lock-session"])
  }
  IdleMonitor {
    enabled: Config.idle.enabled
    timeout: Config.idle.screenOffAfter
    respectInhibitors: true
    onIsIdleChanged: Quickshell.execDetached(["hyprctl", "dispatch", isIdle ? 'hl.dsp.dpms({ action = "disable" })' : 'hl.dsp.dpms({ action = "enable" })'])
  }
}
