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

  // Open the user's terminal (System Settings > Default Apps), optionally running a command.
  function term(args, opts) {
    const o = opts || {}
    const flags = (o.hold ? ["--hold"] : []).concat(o.cls ? ["--class", o.cls] : [])
    Quickshell.execDetached([Paths.cli, "term"].concat(flags, args && args.length ? ["--"].concat(args) : []))
  }

  function sh(command) {
    Quickshell.execDetached(["sh", "-c", command])
  }
}
