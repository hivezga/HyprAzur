pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// Installed themes (`hyprazur theme list --json`) and the one in use. Shared by the
// launcher's theme picker, Appearance and the theme editor; call refresh() before showing.
Singleton {
  id: root

  readonly property var list: cli.data || []
  readonly property string error: cli.error
  readonly property bool loading: cli.loading
  property string current: ""

  function refresh() { cli.run() }
  function clearError() { cli.clearError() }

  property CliJson cli: CliJson { command: [Paths.cli, "theme", "list", "--json"] }

  FileView {
    path: Paths.state + "/current/theme.name"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.current = text().trim()
  }
}
