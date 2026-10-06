pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// "Caffeine": keep the screen awake (no idle lock or screen-off) until turned off.
// Same switch as SUPER + CTRL + I: `hyprazur toggle idle` runs an idle inhibitor
// as the hyprazur-idle-inhibit user unit, which hypridle honors.
Singleton {
  id: root

  property bool active: false

  function toggle() {
    root.active = !root.active          // feels instant; the check below confirms it
    Cli.hyprazur(["toggle", "idle"])
    recheck.restart()
  }

  function refresh() {
    if (!check.running) check.running = true
  }

  Process {
    id: check
    command: ["systemctl", "--user", "is-active", "--quiet", "hyprazur-idle-inhibit.service"]
    onExited: code => root.active = code === 0
  }

  // The keybinding toggles it outside the shell, so look again now and then.
  Timer { interval: 5000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.refresh() }
  Timer { id: recheck; interval: 700; onTriggered: root.refresh() }
}
