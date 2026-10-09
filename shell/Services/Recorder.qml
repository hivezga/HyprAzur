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

  // `hyprazur capture record` tells the shell when it starts or stops (IPC below). While
  // recording, a slow check notices if the recorder quits on its own.
  function refresh() { if (!proc.running) proc.running = true }
  Component.onCompleted: refresh()
  Timer { interval: 5000; repeat: true; running: root.recording; onTriggered: root.refresh() }
  Timer { id: soon; interval: 600; onTriggered: root.refresh() }
  IpcHandler {
    target: "recorder"
    function refresh(): void { soon.restart() }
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
