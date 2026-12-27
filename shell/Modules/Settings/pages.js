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
  ["appearance", "desktop", "bar", "island", "displays", "apprules"],
  ["lock", "privacy", "power", "hardware", "loginboot", "software"],
  ["keyboard", "shortcuts", "mouse"],
  ["apps", "webapps", "terminal", "gaming"],
  ["advanced", "about"]
]

var pages = {
  account: {
    title: "Your Account", icon: "󰀄", chip: "accent", source: "pages/AccountPage.qml",
    keywords: "user profile account picture avatar photo name password login me",
    rows: [
      ["account.name", "Your name", "full name real name"],
      ["account.password", "Change your password", "passwd"],
      ["lock.avatar", "Picture on the lock screen", "avatar"]
    ]
  },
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
      ["notifications.monitor", "Show popups on", "monitor screen display"],
      ["osd.timeout", "Volume & brightness indicator", "osd overlay"]
    ]
  },
  sound: {
    title: "Sound", icon: "󰕾", chip: "magenta", source: "pages/SoundPage.qml",
    keywords: "audio volume output input microphone speakers headphones pipewire mute equalizer eq balance",
    rows: [
      ["sound.devices", "Output & input", "volume speakers microphone"],
      ["sound.device", "Rename or hide a sound device", "name ignore balance left right test"],
      ["sound.cards", "Sound cards", "profile hdmi disable turn off ignore surround"],
      ["sound.maxVolume", "Maximum volume", "boost over 100 louder amplify"],
      ["sound.eq.enabled", "Equalizer", "eq bass treble preset"]
    ]
  },
  appearance: {
    title: "Appearance", icon: "󰏘", chip: "accent", source: "pages/AppearancePage.qml",
    keywords: "theme colors dark light look style",
    rows: [
      ["appearance.theme", "Theme", "color scheme dark light palette"],
      ["appearance.createTheme", "Create a theme", "custom own new colors palette editor from picture wallpaper"],
      ["appearance.accent", "Accent color", "highlight"],
      ["appearance.wallpaper", "Wallpaper", "background desktop picture"],
      ["appearance.wallpaperTransition", "Wallpaper transition", "animation grow fade"],
      ["appearance.followWallpaper", "Colors from the wallpaper", "material you matugen pywal wallbash dynamic adaptive palette"],
      ["appearance.fonts.ui", "Interface font", "typeface text"],
      ["appearance.fonts.mono", "Monospace font", "terminal code typeface"],
      ["appearance.cursor.theme", "Pointer", "cursor mouse size"],
      ["appearance.iconTheme", "Icons", "icon theme papirus"],
      ["appearance.shell.opacity", "Shell transparency", "bar panels blur translucency"],
      ["appearance.shell.fontScale", "Shell text size", "scale bigger smaller"],
      ["appearance.screenCorners", "Rounded screen corners", "corners round screen edges"]
    ]
  },
  themeEditor: {
    parent: "appearance", title: "Theme Editor", icon: "󰏘", chip: "accent", source: "pages/ThemeEditorPage.qml",
    keywords: "custom theme create new colors palette editor own make design", rows: []
  },
  wallpaper: {
    parent: "appearance", title: "Wallpaper", icon: "󰸉", chip: "cyan", source: "pages/WallpaperPage.qml",
    keywords: "background desktop picture image", rows: []
  },
  desktop: {
    title: "Desktop & Windows", icon: "󰖯", chip: "cyan", source: "pages/DesktopPage.qml",
    keywords: "windows tiling gaps borders corners blur shadow animations layout",
    rows: [
      ["capture.freeze", "Freeze the screen while selecting", "screenshot ocr capture still"],
      ["desktop.gaps.inner", "Gaps between windows", "spacing"],
      ["desktop.gaps.outer", "Gaps at screen edges", "spacing margin"],
      ["desktop.border.size", "Border width", "outline"],
      ["desktop.rounding.radius", "Corner radius", "rounded corners rounding"],
      ["desktop.opacity.active", "Focused window opacity", "transparency"],
      ["desktop.opacity.inactive", "Unfocused window opacity", "transparency"],
      ["desktop.opacity.terminalActive", "Terminal opacity", "transparency kitty terminal"],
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
  island: {
    title: "Island", icon: "󰜬", chip: "accent", source: "pages/IslandPage.qml",
    keywords: "dynamic island dock skylight notch cards",
    rows: [
      ["island.on", "Island", "dynamic turn on off"],
      ["bar.island.open", "Open the island with a click or the pointer", "hover"],
      ["bar.island.monitors", "Show the island on", "monitor screen display follow every all several both"],
      ["bar.island.fullscreen", "Island over fullscreen apps", "games videos"],
      ["bar.island.lyrics", "Lyrics", "music song words"],
      ["island.tools", "AI tools", "claude code codex antigravity hooks"],
      ["bar.island.replies", "Show AI replies", "claude codex"],
      ["bar.island.usage", "AI usage", "claude codex limits"],
      ["bar.island.focus", "Focus timer", "pomodoro work break"],
      ["bar.island.todo", "To-do list", "tasks"],
      ["bar.island.memory", "Memory use on the island", "ram"],
      ["bar.island.power", "Charging and battery alerts", "power low"],
      ["bar.island.bluetooth", "Bluetooth alerts", "headphones devices"],
      ["bar.island.github", "GitHub pull requests", "checks reviews merges"],
      ["bar.island.notify", "Notifications on the island", "apps popups"],
      ["island.discord", "Discord on the island", "voice call who is talking"],
      ["island.plugins", "Island plugins", "extensions store"],
      ["bar.island.pet", "Pet", "animal cat dog fox owl"]
    ]
  },
  bar: {
    title: "Bar", icon: "󰍜", chip: "green", source: "pages/BarPage.qml",
    keywords: "panel waybar status bar top bottom left right vertical clock tray widgets modules weather logo",
    rows: [
      ["bar.position", "Bar position", "top bottom left right side vertical edge"],
      ["bar.floating", "Floating bar", "rounded"],
      ["bar.mode", "Modules, island or both", "dynamic island dock"],
      ["bar.shared.media", "Now playing in the bar or island", "music media duplicate"],
      ["bar.shared.clock", "Clock in the bar or island", "time date duplicate"],
      ["bar.shared.microphone", "Microphone in the bar or island", "privacy calls duplicate"],
      ["bar.height", "Bar thickness", "height size"],
      ["bar.margin", "Distance from the screen edge", "margin"],
      ["bar.layout", "Bar modules", "widgets arrange order media tray stats caffeine privacy weather keyboard updates recording eac kernel anticheat"],
      ["bar.logo.icon", "Menu button symbol", "logo icon arch hyprland"],
      ["bar.logo.image", "Menu button picture", "logo image"],
      ["bar.monitors", "Show the bar on", "monitors displays screens"],
      ["bar.clockFormat", "Clock format", "time date 24-hour"],
      ["bar.workspaceStyle", "Workspace indicator", "dots numbers"],
      ["weather.location", "Weather location", "city forecast temperature"],
      ["weather.units", "Weather units", "celsius fahrenheit"],
      ["bar.tray.hidden", "Hidden tray icons", "system tray"]
    ]
  },
  displays: {
    title: "Displays", icon: "󰍹", chip: "blue", source: "pages/DisplaysPage.qml",
    keywords: "monitor screen resolution refresh rate hz scale rotation arrangement vrr freesync gsync hdr brightness",
    rows: [
      ["displays.arrangement", "Arrangement", "position layout drag"],
      ["displays.resolution", "Resolution"],
      ["displays.refresh", "Refresh rate", "hz 144 165 180"],
      ["displays.scale", "Scale", "hidpi zoom size"],
      ["displays.rotation", "Rotation", "portrait transform"],
      ["displays.hdr", "HDR", "high dynamic range color"],
      ["displays.bitdepth", "10-bit color", "hdr depth"],
      ["displays.vrr", "Variable refresh rate", "vrr adaptive sync freesync gsync"],
      ["displays.autoHdr", "HDR in fullscreen", "hdr auto games video"],
      ["displays.brightness", "Brightness", "ddc"],
      ["displays.workspaces", "Workspaces per display"],
      ["displays.nightlight", "Night Light", "blue light warm"]
    ]
  },
  apprules: {
    title: "App Rules", icon: "󰕰", chip: "cyan", source: "pages/AppRulesPage.qml",
    keywords: "window rules workspace always open app application assign monitor float size maximize fullscreen opacity screen share",
    rows: [
      ["apps.rules", "App rules", "always open on workspace display"],
      ["apps.rules.add", "Add an app rule", "new"]
    ]
  },
  nightlight: {
    parent: "displays", title: "Night Light", icon: "󰖔", chip: "orange", source: "pages/NightLightPage.qml",
    keywords: "blue light warm color temperature hyprsunset evening schedule",
    rows: [["nightlight.mode", "Night Light"], ["nightlight.temperature", "Warmth", "temperature kelvin"], ["nightlight.start", "Schedule", "turn on off time"]]
  },
  lock: {
    title: "Lock Screen & Idle", icon: "󰌾", chip: "muted", source: "pages/LockPage.qml",
    keywords: "lock idle timeout sleep suspend screensaver password hyprlock hypridle away",
    rows: [
      ["idle.lockAfter", "Lock the screen after", "timeout"],
      ["idle.screenOffAfter", "Turn screens off after", "dpms blank"],
      ["idle.suspendAfter", "Sleep after", "suspend"],
      ["idle.pause", "Caffeine", "keep awake pause idle locking inhibit coffee"],
      ["lock.clockFormat", "Lock screen clock", "24-hour time"],
      ["lock.background", "Lock screen background", "blur wallpaper"],
      ["lock.monitor", "Lock screen display"],
      ["lock.engine", "Lock screen program", "hyprlock shell"]
    ]
  },
  privacy: {
    title: "Privacy & Security", icon: "󰒃", chip: "orange", source: "pages/PrivacyPage.qml",
    keywords: "privacy security clipboard history passwords cliphist screen capture screencopy permissions plugins recording portal notifications images tracking",
    rows: [
      ["privacy.clipboard.enabled", "Remember what you copy", "clipboard history pause"],
      ["privacy.clipboard.keep", "Keep clipboard history", "wipe clear logout lock"],
      ["privacy.clipboard.maxItems", "Clipboard history size", "items"],
      ["privacy.screencopy.enforce", "Only trusted programs can read the screen", "permissions screencopy plugins"],
      ["privacy.recording.ask", "Ask what to record", "screen recording portal"],
      ["privacy.notifications.images", "Load pictures linked in notifications", "tracking images"]
    ]
  },
  power: {
    title: "Power", icon: "󰐥", chip: "red", source: "pages/PowerPage.qml",
    keywords: "battery performance power saver balanced profile button scheduler sched-ext scx lavd",
    rows: [
      ["power.profile", "Power mode", "performance balanced saver"],
      ["power.powerButton", "Power button"],
      ["power.scheduler", "CPU scheduler", "sched-ext scx lavd bore"]
    ]
  },
  hardware: {
    title: "Graphics & Hardware", icon: "󰢮", chip: "green", source: "pages/HardwarePage.qml",
    keywords: "gpu cpu nvidia amd intel radeon geforce graphics driver vaapi video decoding hardware acceleration shader cache prime hybrid laptop x3d dlss",
    rows: [
      ["hardware.cpu", "This computer", "processor graphics card memory"],
      ["hardware.sessionEnv", "Graphics drivers for apps", "libva glx nvidia environment"],
      ["hardware.browserVideo", "Video decoding on the GPU in browsers", "chromium brave chrome hardware acceleration vaapi youtube"],
      ["hardware.shaderCache", "Bigger shader cache for games", "stutter"],
      ["hardware.offloadApps", "Demanding apps on the dedicated GPU", "prime-run dri_prime hybrid"],
      ["hardware.launch", "Steam launch options for this hardware", "dlss game-performance"]
    ]
  },
  loginboot: {
    title: "Login & Boot", icon: "󰍂", chip: "blue", source: "pages/LoginBootPage.qml",
    keywords: "sddm login screen greeter plymouth splash boot menu limine grub faillock password attempts lockout scheduler",
    rows: [
      ["login.sddm", "Login screen", "sddm greeter"], ["login.plymouth", "Boot splash", "plymouth"],
      ["login.limine", "Boot menu", "limine bootloader"], ["login.apply", "Match the current theme", "colors"],
      ["login.useWallpaper", "Login background", "wallpaper"], ["login.faillock", "Password attempts", "faillock lockout"]
    ]
  },
  software: {
    title: "Software & Updates", icon: "󰏓", chip: "green", source: "pages/SoftwarePage.qml",
    keywords: "update upgrade packages install remove uninstall pacman yay aur apps migrations",
    rows: [
      ["software.updates", "Updates", "upgrade pacman yay"], ["software.migrations", "HyprAzur migrations"],
      ["software.sets", "HyprAzur packages"], ["software.search", "Find software", "install remove aur package"]
    ]
  },
  keyboard: {
    title: "Keyboard", icon: "󰌌", chip: "blue", source: "pages/KeyboardPage.qml",
    keywords: "layout language input source xkb caps lock compose repeat typing",
    rows: [
      ["keyboard.layouts", "Keyboard layouts", "language input sources"],
      ["keyboard.switchCombo", "Switch layouts with"],
      ["keyboard.capsLock", "Caps Lock key", "compose escape control"],
      ["keyboard.extraOptions", "XKB options"],
      ["keyboard.repeatDelay", "Key repeat delay"],
      ["keyboard.repeatRate", "Key repeat rate"],
      ["keyboard.numlock", "Num Lock"]
    ]
  },
  mouse: {
    title: "Mouse & Touchpad", icon: "󰍽", chip: "cyan", source: "pages/MousePage.qml",
    keywords: "pointer cursor speed sensitivity acceleration scroll natural trackpad tap click",
    rows: [
      ["mouse.sensitivity", "Pointer speed", "sensitivity dpi"],
      ["mouse.accel", "Mouse acceleration", "flat adaptive"],
      ["mouse.naturalScroll", "Natural scrolling", "reverse"],
      ["mouse.scrollFactor", "Scroll speed"],
      ["mouse.leftHanded", "Left-handed mouse"],
      ["mouse.followMouse", "Focus follows mouse", "click to focus"],
      ["touchpad.tapToClick", "Tap to click", "touchpad"]
    ]
  },
  shortcuts: {
    title: "Keyboard Shortcuts", icon: "󰌌", chip: "magenta", source: "pages/ShortcutsPage.qml",
    keywords: "keybindings keybinds hotkeys bind rebind keys shortcut custom",
    rows: [["shortcuts.search", "Search shortcuts", "find keybinding"], ["shortcuts.add", "Add a shortcut", "custom new"]]
  },
  apps: {
    title: "Default Apps", icon: "󰀻", chip: "green", source: "pages/DefaultAppsPage.qml",
    keywords: "default applications open with browser file manager terminal editor viewer player mime",
    rows: [
      ["apps.browser", "Web browser", "firefox brave chrome"], ["apps.files", "Folders", "file manager nautilus"],
      ["apps.text", "Text files"], ["apps.image", "Pictures", "image viewer"], ["apps.video", "Videos", "player mpv"],
      ["apps.pdf", "PDF documents"], ["apps.mail", "Email links", "mailto"],
      ["apps.terminal", "Terminal", "kitty foot alacritty"], ["apps.editor", "Editor", "code nvim zed"]
    ]
  },
  webapps: {
    title: "Web Apps", icon: "󰖟", chip: "blue", source: "pages/WebAppsPage.qml",
    keywords: "webapp web app website pwa whatsapp youtube gmail discord spotify chromium brave chrome app mode",
    rows: [
      ["webapps.popular", "Popular web apps", "whatsapp youtube gmail discord spotify netflix telegram chatgpt"],
      ["webapps.add", "Add a website as an app", "custom url"],
      ["webapps.list", "Your web apps", "remove open"]
    ]
  },
  terminal: {
    title: "Terminal & Shell", icon: "󰆍", chip: "muted", source: "pages/TerminalPage.qml",
    keywords: "kitty fish starship prompt font cursor tabs scrollback abbreviations aliases eza bat zoxide chsh",
    rows: [
      ["terminal.kitty.fontFamily", "Terminal font"], ["terminal.kitty.fontSize", "Terminal font size"],
      ["terminal.kitty.padding", "Terminal padding"], ["terminal.kitty.cursorShape", "Terminal cursor"],
      ["terminal.kitty.tabBarStyle", "Terminal tabs"], ["terminal.kitty.scrollback", "Scrollback"],
      ["terminal.fish.starship", "Starship prompt"], ["terminal.fish.modernTools", "Modern tools", "eza bat zoxide"],
      ["terminal.fish.greeting", "Fish greeting"], ["terminal.fish.abbrs", "Abbreviations", "abbr alias"]
    ]
  },
  gaming: {
    title: "Gaming", icon: "󰊗", chip: "red", source: "pages/GamingPage.qml",
    keywords: "games steam proton tearing latency vrr mangohud overlay fps scanout performance",
    rows: [
      ["gaming.performanceAuto", "Performance mode while a game is fullscreen", "game mode fps blur animations efficiency"], ["gaming.tearing", "Allow tearing", "immediate latency"], ["gaming.directScanout", "Direct scanout"],
      ["gaming.immediate", "Games that may tear"], ["gaming.mangohud.position", "MangoHud overlay", "fps counter"],
      ["gaming.mangohud.metrics", "Overlay contents"], ["gaming.mangohud.fpsLimit", "FPS limit", "cap"]
    ]
  },
  advanced: {
    title: "Advanced", icon: "󰒓", chip: "muted", source: "pages/AdvancedPage.qml",
    keywords: "hyprland options variables environment env reset backup config files expert",
    rows: [
      ["advanced.search", "Hyprland options", "variables config"],
      ["env.add", "Environment variables", "env export"],
      ["advanced.reset", "Reset all settings", "defaults factory"]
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
// helpFor(anchor) returns a row's help text (from the schema); matches there rank last.
function search(query, helpFor) {
  var q = query.trim().toLowerCase()
  if (!q) return []
  var words = q.split(/\s+/)
  var hits = function (text) {
    text = text.toLowerCase()
    return words.every(function (w) { return text.indexOf(w) >= 0 })
  }
  // Exact names first, then names that start with the query, pages, then other rows.
  var rank = function (label, base) {
    var l = label.toLowerCase()
    return l === q ? 4 : l.indexOf(q) === 0 ? 3 : base
  }
  var out = []
  for (var id in pages) {
    var p = pages[id]
    if (hits(p.title + " " + p.keywords)) out.push({ page: id, anchor: "", label: p.title, score: rank(p.title, 2), n: out.length })
    for (var r = 0; r < p.rows.length; r++) {
      var row = p.rows[r]
      if (hits(row[1] + " " + (row[2] || ""))) out.push({ page: id, anchor: row[0], label: row[1], score: rank(row[1], 1), n: out.length })
      else if (helpFor && hits(String(helpFor(row[0]) || "").replace(/<[^>]*>/g, ""))) out.push({ page: id, anchor: row[0], label: row[1], score: 0, n: out.length })
    }
  }
  out.sort(function (a, b) { return b.score - a.score || a.n - b.n })
  var seen = {}
  return out.filter(function (r) {
    if (seen[r.label]) return false
    seen[r.label] = true
    return true
  }).slice(0, 40)
}
