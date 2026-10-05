pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Shell settings: built-in defaults, overridden key-by-key by
// ~/.config/hyprazur/shell.json (watched, applied live).
Singleton {
  id: root

  readonly property var defaults: ({
    bar: {
      height: 36,
      margin: 8,          // gap between bar and screen edge
      floating: true,     // rounded "island" bar instead of edge-to-edge
      showOnAllMonitors: true,
      clockFormat: "ddd d MMM   HH:mm",
      workspaces: 5       // persistent workspace dots per monitor
    },
    notifications: {
      timeout: 6000,
      maxPopups: 4,
      position: "top-right"
    },
    osd: {
      timeout: 1400
    },
    idle: {
      // The shell's own idle handling stays off until it replaces hypridle (S4).
      enabled: false,
      lockAfter: 300,
      screenOffAfter: 330
    },
    lock: {
      // When true, `hyprazur lock` uses the shell's lock screen instead of hyprlock.
      useShellLock: false
    },
    launcher: {
      terminal: "kitty"
    }
  })

  property var user: ({})

  readonly property var bar: merge(defaults.bar, user.bar)
  readonly property var notifications: merge(defaults.notifications, user.notifications)
  readonly property var osd: merge(defaults.osd, user.osd)
  readonly property var idle: merge(defaults.idle, user.idle)
  readonly property var lock: merge(defaults.lock, user.lock)
  readonly property var launcher: merge(defaults.launcher, user.launcher)

  function merge(base, over) {
    const out = Object.assign({}, base)
    if (over && typeof over === "object") {
      for (const key in over) out[key] = over[key]
    }
    return out
  }

  FileView {
    path: Paths.config + "/shell.json"
    watchChanges: true
    printErrors: false
    onLoaded: {
      try {
        root.user = JSON.parse(text() || "{}")
      } catch (e) {
        console.warn("Config: ignoring invalid shell.json:", e)
        root.user = {}
      }
    }
    onLoadFailed: root.user = {}
    onFileChanged: reload()
  }
}
