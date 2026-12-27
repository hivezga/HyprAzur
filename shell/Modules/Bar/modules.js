.pragma library
// Bar modules: what can go in the bar (System Settings > Bar arranges them).
// file: QML in widgets/; auto: only appears while it has something to show.

var modules = {
  logo:          { label: "Menu button", icon: "\uF359", file: "Logo.qml", description: "HyprAzur menu (left click) and app launcher (right click)" },
  workspaces:    { label: "Workspaces", icon: "󰕰", file: "Workspaces.qml", description: "Workspaces on this display; click to switch, scroll to move" },
  windowTitle:   { label: "Window title", icon: "󰖯", file: "WindowTitle.qml", description: "Icon and title of the focused window" },
  media:         { label: "Now playing", icon: "󰝚", file: "MediaPill.qml", auto: true, description: "The playing song or video: click play/pause, scroll to skip" },
  clock:         { label: "Clock", icon: "󰥔", file: "Clock.qml", description: "Date and time; click for the calendar" },
  weather:       { label: "Weather", icon: "󰖐", file: "WeatherButton.qml", description: "Current weather; click for the forecast" },
  privacy:       { label: "Privacy", icon: "󰍬", file: "PrivacyIndicator.qml", auto: true, description: "Lights up while an app uses the microphone, camera or shares the screen" },
  recording:     { label: "Recording", icon: "󰑋", file: "RecordingIndicator.qml", auto: true, description: "While recording the screen: elapsed time; click to stop" },
  keyboard:      { label: "Keyboard layout", icon: "󰌌", file: "LayoutIndicator.qml", auto: true, description: "Current keyboard layout (with two or more); click to switch" },
  updates:       { label: "Updates", icon: "󰚰", file: "UpdatesButton.qml", auto: true, description: "How many updates are available; click for Software & Updates" },
  kernel:        { label: "EAC kernel", icon: "󰕥", file: "KernelButton.qml", auto: true, description: "Whether the anti-cheat (EAC) kernel is running (on computers that have one); click to restart into it" },
  tray:          { label: "System tray", icon: "󰀻", file: "Tray.qml", auto: true, description: "Icons of background apps (Steam, Discord…): click, right-click menu, scroll" },
  stats:         { label: "System stats", icon: "󰻠", file: "SystemStats.qml", description: "CPU load and GPU temperature; click for btop" },
  caffeine:      { label: "Caffeine", icon: "󰛊", file: "CaffeineButton.qml", description: "Keeps the screen awake while the cup is full" },
  controlCenter: { label: "Control center", icon: "󰒓", file: "ControlButton.qml", description: "Network, volume and Bluetooth at a glance; click for quick toggles, sliders and media" },
  audio:         { label: "Volume", icon: "󰕾", file: "AudioButton.qml", description: "Click for sound settings, scroll to change volume, right-click to mute" },
  network:       { label: "Network", icon: "󰖩", file: "NetworkButton.qml", description: "Connection status; click for Wi-Fi & network" },
  bluetooth:     { label: "Bluetooth", icon: "󰂯", file: "BluetoothButton.qml", auto: true, description: "Bluetooth status and devices" },
  btDevices:     { label: "Bluetooth devices", icon: "󰋋", file: "BluetoothDevices.qml", auto: true, description: "Connected headsets, controllers and mice with their battery; click for Bluetooth, right-click to switch audio" },
  notifications: { label: "Notifications", icon: "󰂚", file: "NotificationBell.qml", description: "Notification center; right-click for do not disturb" },
  power:         { label: "Power", icon: "󰐥", file: "PowerButton.qml", description: "Lock, sleep, log out, restart, shut down" }
}

var zones = ["start", "center", "end"]

// The same as the default of bar.layout in default/settings/schema.json, which is what a bar
// nobody rearranged shows: change both.
var defaultLayout = {
  start: ["logo", "workspaces", "windowTitle"],
  center: ["media", "clock", "weather"],
  end: ["privacy", "recording", "keyboard", "updates", "kernel", "tray", "stats", "caffeine", "btDevices", "controlCenter", "notifications", "power"]
}

// The layout with unknown ids and duplicates dropped (a module appears at most once).
function clean(layout) {
  var src = layout && typeof layout === "object" ? layout : defaultLayout
  var seen = {}
  var out = {}
  for (var z = 0; z < zones.length; z++) {
    var list = Array.isArray(src[zones[z]]) ? src[zones[z]] : []
    out[zones[z]] = list.filter(function (id) {
      if (!modules[id] || seen[id]) return false
      seen[id] = true
      return true
    })
  }
  return out
}

// The layout while the island is there: without the modules it shows itself (taken). In the
// middle of the bar it also needs the room, so the rest of what's there moves next to the
// notifications (or to the end of the bar). That stays so while the island is on another
// monitor: only the modules it can take over (shared) come back to the middle then.
function withIsland(layout, taken, centered, shared) {
  var out = {}
  zones.forEach(function (z) { out[z] = layout[z].filter(function (id) { return taken.indexOf(id) < 0 }) })
  if (!centered) return out
  var at = ["notifications", "power"].map(function (id) { return out.end.indexOf(id) }).filter(function (i) { return i >= 0 })
  out.end.splice.apply(out.end, [at.length ? Math.min.apply(null, at) : out.end.length, 0].concat(out.center.filter(function (id) { return shared.indexOf(id) < 0 })))
  // In the order the island has them.
  out.center = shared.filter(function (id) { return out.center.indexOf(id) >= 0 })
  return out
}

// Modules not placed anywhere.
function unused(layout) {
  var l = clean(layout)
  var used = l.start.concat(l.center, l.end)
  return Object.keys(modules).filter(function (id) { return used.indexOf(id) < 0 })
}
