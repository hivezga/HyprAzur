pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// Whether gpu-screen-recorder is recording (hyprazur capture record), and for how long.
Singleton {
  id: root

  property int users: 0
  property bool recording: false
  property real since: 0

  function stop() { Quickshell.execDetached([Paths.cli, "capture", "record"]) }

  Timer {
    interval: 2000
    repeat: true
    running: root.users > 0
    triggeredOnStart: true
    onTriggered: if (!proc.running) proc.running = true
  }
  Process {
    id: proc
    command: ["pgrep", "-f", "^gpu-screen-recorder"]
    onExited: code => {
      const on = code === 0
      if (on && !root.recording) root.since = Date.now()
      root.recording = on
    }
  }
}
