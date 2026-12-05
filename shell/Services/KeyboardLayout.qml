pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.Commons

// The active keyboard layout (System Settings > Keyboard lists them).
Singleton {
  id: root

  readonly property var layouts: Config.get("keyboard.layouts") || []
  property int index: 0
  property string name: ""        // e.g. "English (US)"
  readonly property string code: layouts.length ? String((layouts[Math.min(index, layouts.length - 1)] || {}).layout || "").toUpperCase() : ""

  function next() { Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", "next"]) }
  function refresh() { proc.running = true }

  Component.onCompleted: refresh()
  onLayoutsChanged: refresh()
  Connections {
    target: Hyprland
    function onRawEvent(event) { if (event.name === "activelayout") root.refresh() }
  }
  Process {
    id: proc
    command: ["hyprctl", "devices", "-j"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const kbs = JSON.parse(text).keyboards || []
          const main = kbs.find(k => k.main) || kbs[0]
          if (main) { root.index = main.active_layout_index || 0; root.name = main.active_keymap || "" }
        } catch (e) { console.warn("KeyboardLayout:", e) }
      }
    }
  }
}
