.pragma library
// System Settings page registry: sidebar order, icons and the search index.
//
// Each page: title, icon (Nerd Font glyph), chip (a Theme color name),
// source (QML file in pages/), keywords, and rows = [[anchor, label, extra keywords]]
// for search. A row's anchor is its settings key (or the `anchor` set on the row).
// Pages with `parent` are sub-pages: not in the sidebar, reached from their parent.

var groups = [
  ["network", "bluetooth"],
  ["notifications", "sound"],
  ["appearance", "desktop", "bar", "displays"],
  ["lock", "power", "loginboot", "software"],
  ["keyboard", "shortcuts", "mouse"],
  ["apps", "terminal", "gaming"],
  ["advanced", "about"]
]

var pages = {
  network: {
    title: "Wi-Fi & Network", icon: "󰖩", chip: "blue", source: "pages/NetworkPage.qml",
    keywords: "wifi wireless internet ethernet wired lan connection password vpn",
    rows: [["net.wifi", "Wi-Fi"], ["net.advanced", "Advanced network settings", "nm-connection-editor nmtui ip dns"]]
  },
  bluetooth: {
    title: "Bluetooth", icon: "󰂯", chip: "blue", source: "pages/BluetoothPage.qml",
    keywords: "devices pair headphones mouse keyboard controller",
    rows: [["bt.power", "Bluetooth"]]
  },
  notifications: {
    title: "Notifications", icon: "󰂚", chip: "red", source: "pages/NotificationsPage.qml",
    keywords: "alerts popups do not disturb dnd banners osd",
    rows: [
      ["notif.dnd", "Do not disturb", "silence quiet focus"],
      ["notifications.position", "Popup position", "corner"],
      ["notifications.timeout", "Show popups for", "duration timeout"],
      ["notifications.maxPopups", "Popups on screen at once"],
      ["osd.timeout", "Volume & brightness indicator", "osd overlay"]
    ]
  },
  sound: {
    title: "Sound", icon: "󰕾", chip: "magenta", source: "pages/SoundPage.qml",
    keywords: "audio volume output input microphone speakers headphones pipewire mute",
    rows: [["sound.devices", "Output & input", "volume speakers microphone"]]
  },
  appearance: {
    title: "Appearance", icon: "󰏘", chip: "accent", source: "pages/AppearancePage.qml",
    keywords: "theme colors dark light look style",
    rows: [
      ["appearance.theme", "Theme", "color scheme dark light palette"],
      ["appearance.accent", "Accent color", "highlight"],
      ["appearance.wallpaper", "Wallpaper", "background desktop picture"],
      ["appearance.fonts.ui", "Interface font", "typeface text"],
      ["appearance.fonts.mono", "Monospace font", "terminal code typeface"],
      ["appearance.cursor.theme", "Pointer", "cursor mouse size"],
      ["appearance.iconTheme", "Icons", "icon theme papirus"],
      ["appearance.shell.opacity", "Shell transparency", "bar panels blur translucency"],
      ["appearance.shell.fontScale", "Shell text size", "scale bigger smaller"]
    ]
  },
  wallpaper: {
    parent: "appearance", title: "Wallpaper", icon: "󰸉", chip: "cyan", source: "pages/WallpaperPage.qml",
    keywords: "background desktop picture image", rows: []
  },
  desktop: {
    title: "Desktop & Windows", icon: "󰖯", chip: "cyan", source: "pages/DesktopPage.qml",
    keywords: "windows tiling gaps borders corners blur shadow animations layout",
    rows: [
      ["desktop.gaps.inner", "Gaps between windows", "spacing"],
      ["desktop.gaps.outer", "Gaps at screen edges", "spacing margin"],
      ["desktop.border.size", "Border width", "outline"],
      ["desktop.rounding.radius", "Corner radius", "rounded corners rounding"],
      ["desktop.opacity.active", "Focused window opacity", "transparency"],
      ["desktop.opacity.inactive", "Unfocused window opacity", "transparency"],
      ["desktop.opacity.terminalActive", "Terminal opacity", "transparency kitty"],
      ["desktop.dim.inactive", "Dim unfocused windows"],
      ["desktop.shadow.enabled", "Shadows", "drop shadow"],
      ["desktop.blur.enabled", "Blur", "frosted glass translucency"],
      ["desktop.blur.size", "Blur size"],
      ["desktop.blur.passes", "Blur passes", "quality"],
      ["desktop.animations.enabled", "Animations", "motion effects"],
      ["desktop.animations.style", "Animation style", "springy smooth snappy minimal"],
      ["desktop.animations.speed", "Animation speed", "faster slower"],
      ["desktop.layout.default", "Tiling layout", "dwindle master scrolling"],
      ["desktop.layout.masterRatio", "Main window size", "master ratio mfact"],
      ["desktop.behavior.focusOnActivate", "Focus windows that ask for attention", "activate urgent"],
      ["desktop.behavior.resizeOnBorder", "Resize by dragging borders"],
      ["desktop.behavior.workspaceBackAndForth", "Switch back to the previous workspace", "back and forth"],
      ["desktop.groupbar.height", "Tab bar height", "group groupbar tabs"]
    ]
  },
  bar: {
    title: "Top Bar", icon: "󰍜", chip: "green", source: "pages/BarPage.qml",
    keywords: "panel waybar status bar clock tray widgets",
    rows: [
      ["bar.floating", "Floating bar", "island"],
      ["bar.height", "Bar height"],
      ["bar.margin", "Distance from the screen edge", "margin"],
      ["bar.monitors", "Show the bar on", "monitors displays screens"],
      ["bar.clockFormat", "Clock format", "time date 24-hour"],
      ["bar.workspaceStyle", "Workspace indicator", "dots numbers"],
      ["bar.widgets.media", "Now playing", "music media player"],
      ["bar.widgets.tray", "System tray", "tray icons"],
      ["bar.widgets.stats", "System stats", "cpu gpu memory temperature"],
      ["bar.widgets.windowTitle", "Window title"]
    ]
  },
  about: {
    title: "About", icon: "󰋼", chip: "muted", source: "pages/AboutPage.qml",
    keywords: "version system information hardware cpu gpu memory kernel",
    rows: [["about.version", "HyprAzur version"], ["about.copy", "Copy system info"]]
  }
}

function has(id) {
  return pages[id] !== undefined
}

// Sidebar model: [{ kind: "page", id } | { kind: "sep" }], only pages that exist.
function sidebar() {
  var out = []
  for (var g = 0; g < groups.length; g++) {
    var items = groups[g].filter(has)
    if (!items.length) continue
    if (out.length) out.push({ kind: "sep", id: "sep" + g })
    for (var i = 0; i < items.length; i++) out.push({ kind: "page", id: items[i] })
  }
  return out
}

// Search: pages whose title/keywords match, and rows whose label/keywords match.
function search(query) {
  var q = query.trim().toLowerCase()
  if (!q) return []
  var words = q.split(/\s+/)
  var hits = function (text) {
    text = text.toLowerCase()
    return words.every(function (w) { return text.indexOf(w) >= 0 })
  }
  var out = []
  for (var id in pages) {
    var p = pages[id]
    if (hits(p.title + " " + p.keywords)) out.push({ page: id, anchor: "", label: p.title, score: 2 })
    for (var r = 0; r < p.rows.length; r++) {
      var row = p.rows[r]
      if (hits(row[1] + " " + (row[2] || ""))) out.push({ page: id, anchor: row[0], label: row[1], score: 1 })
    }
  }
  out.sort(function (a, b) { return b.score - a.score })
  return out.slice(0, 40)
}
