//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Services
import "Modules/Bar"
import "Modules/Notifications"
import "Modules/Launcher"
import "Modules/Panels"
import "Modules/Osd"
import "Modules/Cheatsheet"
import "Modules/Lock"
import "Modules/Wallpaper"
import "Modules/Settings"
import "Modules/Session"
import "Modules/Overview"
import "Modules/Corners"

// HyprAzur Shell entry point (run by hyprazur-shell.service: qs -p <this dir>).
ShellRoot {
  // Hot reload only in a development install (a git checkout): an installed copy is
  // replaced by `hyprazur update`, which restarts the shell once it's done.
  settings.watchFiles: devCheckout.text() !== ""
  FileView {
    id: devCheckout
    path: Paths.root + "/.git/HEAD"
    blockLoading: true
    printErrors: false
  }

  Background {}
  Bar {}
  IslandSpace {}
  Corners {}
  Popups {}
  Launcher {}
  Panels {}
  Osd {}
  Cheatsheet {}
  Lock {}
  Idle {}
  SystemSettings {}
  Session {}
  Overview {}
}
