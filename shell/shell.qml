//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
import QtQuick
import Quickshell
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

// HyprAzur Shell entry point (run by hyprazur-shell.service: qs -p <this dir>).
ShellRoot {
  Background {}
  Bar {}
  Popups {}
  Launcher {}
  Panels {}
  Osd {}
  Cheatsheet {}
  Lock {}
  Idle {}
  SystemSettings {}
  Session {}
}
