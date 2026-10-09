pragma Singleton
import QtQuick
import Quickshell
import qs.Commons

// Performance mode (default/hypr/perf.lua): on by hand, or automatically while a game
// is fullscreen. Hyprland writes the state; Theme reads it (and stills the shell).
Singleton {
  readonly property bool active: Theme.perf.active === true
  readonly property bool manual: Theme.perf.manual === true
  readonly property bool forGame: Theme.perf.reason === "game"

  function toggle() { Cli.hyprazur(["toggle", "perf"]) }
}
