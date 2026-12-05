pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// Wallpapers for the current theme plus your own folder (`hyprazur bg list`) and the
// one showing. Shared by the launcher's wallpaper picker and System Settings.
Singleton {
  id: root

  readonly property var files: (list.data || "").split("\n").filter(l => l)
  readonly property string error: list.error || change.error
  readonly property bool busy: change.loading
  property string current: ""

  function refresh() {
    list.run()
    currentProc.running ? (_currentAgain = true) : (currentProc.running = true)
  }

  // Show `path` now, then re-read once hyprazur has switched.
  function set(path) {
    current = path
    _change([Paths.cli, "bg", "set", path])
  }
  function next() { _change([Paths.cli, "bg", "next"]) }
  function clearError() { list.clearError(); change.clearError() }

  function _change(command) {
    change.command = command
    change.run()
  }

  property bool _currentAgain: false

  property CliJson list: CliJson { command: [Paths.cli, "bg", "list"]; expectJson: false }
  property CliJson change: CliJson { expectJson: false; onLoaded: root.refresh(); onFailed: root.refresh() }

  Process {
    id: currentProc
    command: ["readlink", "-f", Paths.background]
    stdout: StdioCollector { onStreamFinished: root.current = text.trim() }
    onRunningChanged: if (!running && root._currentAgain) { root._currentAgain = false; Qt.callLater(() => currentProc.running = true) }
  }
}
