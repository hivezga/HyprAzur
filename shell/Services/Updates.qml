pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// Pending package updates, checked a couple of minutes after login and then hourly
// while the Updates module is in the bar (checkupdates: no root, no lock).
Singleton {
  id: root

  property int users: 0
  property int count: 0
  property int aur: 0
  property var items: []
  property real checked: 0
  readonly property bool checking: proc.running

  function check() { if (!proc.running) proc.running = true }

  Timer {
    interval: root.checked ? 60 * 60 * 1000 : 2 * 60 * 1000
    repeat: true
    running: root.users > 0
    onTriggered: root.check()
  }
  Process {
    id: proc
    command: [Paths.cli, "settings", "updates"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const d = JSON.parse(text)
          if (!d.error) { root.count = d.repo + d.aur; root.aur = d.aur; root.items = d.items || [] }
        } catch (e) { console.warn("Updates:", e) }
        root.checked = Date.now()
      }
    }
  }
}
