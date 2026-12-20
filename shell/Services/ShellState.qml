pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.Commons

// UI state shared by every module, plus the global shortcuts Hyprland triggers
// (bindings use hl.dsp.global("hyprazur:<name>")).
Singleton {
  id: root

  // The launcher handles every list-style picker.
  property bool launcherOpen: false
  property string launcherMode: "apps"   // apps | menu | power | theme | wallpaper | emoji | clipboard | audio

  // A single dropdown panel at a time (opened from the bar or a shortcut).
  // control | audio | bluetooth | network | power (the last four open the control
  // center at that detail) | calendar | weather | notifications
  property string panel: ""
  property bool cheatsheetOpen: false
  property bool overviewOpen: false
  // The button last clicked (and when): panels it opens grow out of it.
  property var clickOrigin: null
  property real clickOriginAt: 0
  property bool barVisible: true

  // System Settings is a real (floating) window, so overlays don't close it.
  property bool settingsOpen: false
  property string settingsPage: ""       // page id to show; "" = last page
  property int settingsRequest: 0        // bumps on every open request (re-focus, change page)
  property string themeEditTarget: ""    // theme the theme editor opens ("" = a new theme)

  // Overlays open on the monitor that has focus, or the one whose bar was just clicked.
  readonly property string focusedMonitor: Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""
  property var clickScreen: null
  // Decided once, when an overlay opens: it then stays on that screen instead of
  // following the pointer to another monitor (focus follows the mouse).
  function targetScreenName() {
    return root.clickScreen && Date.now() - root.clickOriginAt < 600 ? root.clickScreen.name : root.focusedMonitor
  }
  function screenNamed(name) {
    return Quickshell.screens.find(s => s.name === name) || Quickshell.screens.find(s => s.name === root.focusedMonitor)
      || Quickshell.screens[0]
  }

  function openLauncher(mode) {
    // The power picker is the full-screen session menu now.
    if (mode === "power") { openSession(); return }
    closeAll()
    root.launcherMode = mode
    root.launcherOpen = true
  }

  function toggleLauncher(mode) {
    if (root.launcherOpen && root.launcherMode === mode) root.launcherOpen = false
    else openLauncher(mode)
  }

  // When a click outside a panel closes it, that same click may land on the
  // bar button that opened it; don't let it reopen the panel right away.
  property string _closedPanel: ""
  property real _closedAt: 0

  function panelDismissed() {
    root._closedPanel = root.panel
    root._closedAt = Date.now()
    root.panel = ""
  }

  function togglePanel(name) {
    if (root.panel === "" && root._closedPanel === name && Date.now() - root._closedAt < 300) return
    const next = root.panel === name ? "" : name
    closeAll()
    root.panel = next
  }

  // The session menu (lock, sleep, log out, restart, shut down).
  property bool sessionOpen: false
  function openSession() {
    closeAll()
    root.sessionOpen = true
  }

  function openOverview() {
    closeAll()
    root.overviewOpen = true
  }

  function toggleCheatsheet() {
    const next = !root.cheatsheetOpen
    closeAll()
    root.cheatsheetOpen = next
  }

  function openSettings(page) {
    closeAll()
    root.settingsPage = page || ""
    root.settingsOpen = true
    root.settingsRequest++
  }

  function toggleSettings() {
    if (root.settingsOpen) root.settingsOpen = false
    else openSettings("")
  }

  function closeAll() {
    root.sessionOpen = false
    root.launcherOpen = false
    root.panel = ""
    root.cheatsheetOpen = false
    root.overviewOpen = false
  }

  readonly property var shortcuts: [
    { name: "settings", description: "System Settings", run: () => root.openSettings("") },
    { name: "launcher", description: "App launcher", run: () => root.toggleLauncher("apps") },
    { name: "menu", description: "HyprAzur menu", run: () => root.toggleLauncher("menu") },
    { name: "power", description: "Power menu", run: () => root.sessionOpen ? root.sessionOpen = false : root.openSession() },
    { name: "theme", description: "Theme picker", run: () => root.toggleLauncher("theme") },
    { name: "wallpaper", description: "Wallpaper picker", run: () => root.toggleLauncher("wallpaper") },
    { name: "emoji", description: "Emoji picker", run: () => root.toggleLauncher("emoji") },
    { name: "clipboard", description: "Clipboard history", run: () => root.toggleLauncher("clipboard") },
    { name: "cheatsheet", description: "Keybindings", run: () => root.toggleCheatsheet() },
    { name: "overview", description: "Workspace overview", run: () => root.overviewOpen ? root.overviewOpen = false : root.openOverview() },
    { name: "bar", description: "Toggle bar", run: () => root.barVisible = !root.barVisible },
    { name: "panel-audio", description: "Audio panel", run: () => root.togglePanel("audio") },
    { name: "audio-switch", description: "Switch audio device", run: () => root.toggleLauncher("audio") },
    { name: "panel-bluetooth", description: "Bluetooth panel", run: () => root.togglePanel("bluetooth") },
    { name: "panel-network", description: "Network panel", run: () => root.togglePanel("network") },
    { name: "panel-power", description: "Power panel", run: () => root.togglePanel("power") },
    { name: "panel-calendar", description: "Calendar", run: () => root.togglePanel("calendar") },
    { name: "notifications", description: "Notification center", run: () => root.togglePanel("notifications") },
    { name: "notification-dismiss", description: "Dismiss notification", run: () => Notifs.dismissLatest() },
    { name: "notification-dismiss-all", description: "Dismiss all notifications", run: () => Notifs.dismissAll() },
    { name: "dnd", description: "Do not disturb", run: () => Notifs.toggleDnd() }
  ]

  Variants {
    model: root.shortcuts
    GlobalShortcut {
      required property var modelData
      appid: "hyprazur"
      name: modelData.name
      description: modelData.description
      onPressed: modelData.run()
    }
  }

  // Same actions for scripts: qs -p ~/.local/share/hyprazur/shell ipc call shell run <name>
  IpcHandler {
    target: "shell"
    function run(name: string): void {
      const s = root.shortcuts.find(x => x.name === name)
      if (s) s.run()
    }
    function close(): void { root.closeAll() }
  }

  // Runtime toggles that survive a restart or a new login (do not disturb, bar visibility).
  FileView {
    id: persisted
    path: Paths.state + "/shell-state.json"
    blockLoading: true
    atomicWrites: true
    printErrors: false
    onLoaded: {
      try {
        const d = JSON.parse(text())
        if (typeof d.dnd === "boolean") Notifs.dnd = d.dnd
        if (typeof d.barVisible === "boolean") root.barVisible = d.barVisible
      } catch (e) { console.warn("ShellState:", e) }
      root._persistReady = true
    }
    onLoadFailed: root._persistReady = true
  }
  property bool _persistReady: false
  function savePersisted() {
    if (_persistReady) persisted.setText(JSON.stringify({ dnd: Notifs.dnd, barVisible: root.barVisible }) + "\n")
  }
  onBarVisibleChanged: savePersisted()
  Connections {
    target: Notifs
    function onDndChanged() { root.savePersisted() }
  }

  // qs -p ~/.local/share/hyprazur/shell ipc call settings open <page>   (or: hyprazur settings <page>)
  IpcHandler {
    target: "settings"
    function open(page: string): void { root.openSettings(page) }
    function toggle(): void { root.toggleSettings() }
    function close(): void { root.settingsOpen = false }
  }
}
