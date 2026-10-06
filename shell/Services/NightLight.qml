pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// Whether Night Light (hyprsunset) is on right now; toggled like SUPER + CTRL + N.
Singleton {
  id: root

  property int users: 0
  property bool active: false

  function toggle() {
    active = !active                      // show it at once; the check below confirms
    Quickshell.execDetached([Paths.cli, "toggle", "nightlight"])
    confirm.restart()
  }
  function refresh() { if (!proc.running) proc.running = true }

  Timer { id: confirm; interval: 1200; onTriggered: root.refresh() }
  Timer { interval: 5000; repeat: true; running: root.users > 0; triggeredOnStart: true; onTriggered: root.refresh() }
  Process {
    id: proc
    command: ["pgrep", "-x", "hyprsunset"]
    onExited: code => root.active = code === 0
  }
}
