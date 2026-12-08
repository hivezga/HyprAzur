pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// The running kernel and the anti-cheat (EAC) kernel's firmware boot entry
// (`hyprazur kernel status`). The kernel only changes with a restart, so this is read
// once, and again after asking for the EAC kernel (`next`: it starts on the next restart).
Singleton {
  id: root

  property string release: ""
  property bool eac: false          // running the EAC kernel
  property string entry: ""         // its boot entry ("" = this computer has none)
  property bool next: false
  readonly property bool available: eac || entry !== ""

  function refresh() { if (!status.running) status.running = true }
  // Asks for the password (polkit), selects the EAC kernel for one boot and restarts.
  // Detached: the restart closes the shell, and would take a child of the shell with it.
  function restartIntoEac() {
    Cli.hyprazur(["kernel", "eac"])
    recheck.restart()
  }
  // Still here after a while: the restart was cancelled or held back.
  Timer { id: recheck; interval: 20000; onTriggered: root.refresh() }

  Component.onCompleted: refresh()

  Process {
    id: status
    command: [Paths.cli, "kernel", "status"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const d = JSON.parse(text)
          root.release = d.release; root.eac = d.eac; root.entry = d.entry; root.next = d.next
        } catch (e) { console.warn("Kernel:", e) }
      }
    }
  }
}
