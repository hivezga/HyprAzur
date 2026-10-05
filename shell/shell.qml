//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma IconTheme Papirus-Dark
import QtQuick
import Quickshell
import qs.Commons
import qs.Services
import "Modules/Bar"
import "Modules/Notifications"

// HyprAzur Shell entry point (run by hyprazur-shell.service: qs -p <this dir>).
ShellRoot {
  Bar {}
  Popups {}
}
