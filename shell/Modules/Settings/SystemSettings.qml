import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Services

// System Settings: a real floating window (SUPER + I, `hyprazur settings [page]`).
// Hyprland floats and centers it (default/hypr/apps/system.lua).
Scope {
  id: root

  // Lives outside the window so it survives the window closing.
  ConfirmRevert {}

  LazyLoader {
    id: loader
    active: ShellState.settingsOpen

    FloatingWindow {
      id: window
      title: "System Settings"
      implicitWidth: 1060
      implicitHeight: 700
      minimumSize: Qt.size(820, 540)
      color: "transparent"

      onClosed: {
        Settings.flush()
        ShellState.settingsOpen = false
      }

      SettingsWindow {
        id: content
        anchors.fill: parent
        focus: true
        onCloseRequested: {
          Settings.flush()
          ShellState.settingsOpen = false
        }
      }

      property bool shown: false
      Timer { running: true; interval: 300; onTriggered: window.shown = true }

      Connections {
        target: ShellState
        enabled: window.shown
        // Opened again while open: switch page and bring the window forward.
        function onSettingsRequestChanged() {
          if (ShellState.settingsPage) content.open(ShellState.settingsPage, "")
          Hyprland.dispatch('hl.dsp.focus({ window = "title:^System Settings$" })')
        }
      }

      Component.onCompleted: {
        content.open(ShellState.settingsPage || content.lastPage || "appearance", "")
      }
    }
  }
}
