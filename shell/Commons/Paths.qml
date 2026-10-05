pragma Singleton
import QtQuick
import Quickshell

// Well-known locations shared by every module.
Singleton {
  readonly property string home: Quickshell.env("HOME")
  readonly property string root: Quickshell.env("HYPRAZUR_PATH") || home + "/.local/share/hyprazur"
  readonly property string state: (Quickshell.env("XDG_STATE_HOME") || home + "/.local/state") + "/hyprazur"
  readonly property string config: (Quickshell.env("XDG_CONFIG_HOME") || home + "/.config") + "/hyprazur"
  readonly property string currentTheme: state + "/current/theme"
  readonly property string background: state + "/current/background"
  readonly property string cli: home + "/.local/bin/hyprazur"
}
