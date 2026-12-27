pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons

// The dynamic island (island/, its own program). System Settings > Bar chooses modules, the
// island or both (bar.mode), and for what both can show, which of them does (bar.shared.*).
// While the island isn't really running (being built, stopped, crashed) the bar shows everything.
Singleton {
  id: root

  readonly property string mode: Config.bar.mode || "modules"
  readonly property bool wanted: mode !== "modules"
  property bool running: false
  readonly property bool active: wanted && running
  // Instead of the bar.
  readonly property bool alone: active && mode === "island"
  readonly property var shared: Config.bar.shared || ({})

  // The monitors it stays on ("*": all of them; none: it goes where you are). Like the island
  // itself, those that aren't connected don't count.
  readonly property var fixed: {
    const names = (Config.bar.island || {}).monitors || []
    return Quickshell.screens.map(s => s.name).filter(n => names.indexOf("*") >= 0 || names.indexOf(n) >= 0)
  }
  // Whether it is, or can come, on this monitor. The bars on the others keep everything;
  // where it can come but isn't now, its place is filled with the bar's own modules.
  function covers(monitorName) { return active && (fixed.length === 0 || fixed.indexOf(monitorName) >= 0) }
  // Whether it shows on this monitor now. It says so itself: it stays while it's open, even if
  // you go to another one.
  function here(monitorName) { return covers(monitorName) && (state.monitors || [ShellState.focusedMonitor]).indexOf(monitorName) >= 0 }

  // Which bar module shows the same as each shared feature. The privacy module only
  // leaves out the microphone.
  readonly property var modules: ({ clock: "clock", media: "media" })
  function taken(monitorName) { return Object.keys(modules).filter(f => shows(f, monitorName)).map(f => modules[f]) }

  function shows(feature, monitorName) { return here(monitorName) && (alone || shared[feature] !== "bar") }

  // What to keep free of windows at the top of the screen when there's no bar: as much as a bar
  // there would, and at least down to the lower edge of the island (core/src/island.rs places it).
  readonly property int space: {
    const height = Config.bar.height || 36, edge = Config.bar.floating ? Config.bar.margin || 0 : 0, pill = 37
    const top = (Config.bar.position || "top") === "top" ? Math.max(0, edge + Math.floor((height - pill) / 2) + 1) : 8
    return Math.max(edge + height, top + pill)
  }

  // Apps picked in System Settings > Island: their notifications come up there. Under a
  // fullscreen window the island is gone, so the popup shows after all.
  readonly property var options: Config.bar.island || ({})
  readonly property var apps: (options.notify || []).map(a => String(a).trim().toLowerCase()).filter(a => a)
  readonly property bool overFullscreen: options.fullscreen === true
  // A window fills each of the island's monitors. Maximized ones count for Hyprland too, but
  // leave it alone.
  function buried() {
    if (overFullscreen) return false
    const monitors = fixed.length ? Hyprland.monitors.values.filter(m => fixed.indexOf(m.name) >= 0) : [Hyprland.focusedMonitor]
    return monitors.length > 0 && monitors.every(m => {
      const ws = m ? m.activeWorkspace : null
      return !!ws && ws.hasFullscreen && ws.toplevels.values.some(t => !t.wayland || t.wayland.fullscreen)
    })
  }
  function notifies(n) {
    if (!active || apps.length === 0 || buried()) return false
    // The island goes by the name in the app's desktop entry, and knows Telegram by any of its names.
    const entry = DesktopEntries.byId(n.desktopEntry || "") || DesktopEntries.heuristicLookup(n.desktopEntry || n.appName || "")
    const names = [n.appName, n.desktopEntry, entry ? entry.name : ""].filter(a => a).map(a => String(a).toLowerCase())
    return names.some(a => apps.indexOf(a) >= 0) || names.some(a => a.includes("telegram")) && apps.some(a => a.includes("telegram"))
  }

  // What only the running island knows, for System Settings > Island: the AI tools it found,
  // the apps it heard from, Discord and plugins (island/crates/skylight/src/linux/panel.rs).
  property var state: ({})
  FileView {
    id: file
    path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/hyprazur-island.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { try { root.state = JSON.parse(text()) } catch (e) {} }
    onLoadFailed: root.state = {}
  }
  // Something for it to do. Its answer is a new state.
  function ask(what) {
    if (root.running) Quickshell.execDetached([Paths.cli, "island", "ask", JSON.stringify(what)])
  }

  function refresh() {
    if (!check.running) check.running = true
  }
  onWantedChanged: { checks = 0; if (!wanted) running = false; refresh() }

  Process {
    id: check
    // The socket is there once it's on screen, not while it's still being built.
    command: ["sh", "-c", "systemctl --user is-active --quiet hyprazur-island.service && [ -S \"$XDG_RUNTIME_DIR/skylight.sock\" ]"]
    onExited: code => {
      root.running = root.wanted && code === 0
      root.checks = root.running ? 0 : root.checks + 1
      if (root.running) file.reload()
    }
  }
  // The island's service says when it comes and goes (IPC); a slow check catches anything else.
  // While it's starting (the first time it's built, for minutes) it is checked often: until the
  // bar knows it's there, both show the clock and the music.
  property int checks: 0       // in a row that didn't find it
  Timer { interval: root.running || root.checks > 200 ? 60000 : 3000; running: root.wanted; repeat: true; triggeredOnStart: true; onTriggered: root.refresh() }
  Timer { id: soon; interval: 300; onTriggered: root.refresh() }
  IpcHandler {
    target: "island"
    function refresh(): void { soon.restart() }
  }
}
