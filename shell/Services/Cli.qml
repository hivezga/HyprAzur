pragma Singleton
import QtQuick
import Quickshell
import qs.Commons

// Fire-and-forget helpers for running commands from the shell.
Singleton {
  // Run the hyprazur command (e.g. Cli.hyprazur(["theme", "set", "nord"])).
  function hyprazur(args) {
    Quickshell.execDetached([Paths.cli].concat(args))
  }

  // Launch an app as its own systemd scope.
  function launch(args) {
    Quickshell.execDetached(["app2unit", "--"].concat(args))
  }

  function sh(command) {
    Quickshell.execDetached(["sh", "-c", command])
  }
}
