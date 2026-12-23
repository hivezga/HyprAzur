import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Components
import qs.Services

// The launcher: one search-driven overlay for apps, the HyprAzur menu and every picker.
Scope {
  id: root

  readonly property bool open: ShellState.launcherOpen
  readonly property string mode: ShellState.launcherMode
  property string query: ""
  property int selected: 0
  property var backStack: []

  readonly property var themes: Themes.list
  readonly property var wallpapers: Wallpapers.files
  property var clips: []
  property var emojis: []
  readonly property string currentTheme: Themes.current
  readonly property string currentWallpaper: Wallpapers.current

  // Apps show as a grid of big icons until you type; typing switches to a ranked list.
  readonly property bool appGrid: mode === "apps" && query.trim() === ""
  readonly property bool gridMode: mode === "theme" || mode === "wallpaper" || appGrid
  readonly property int columns: mode === "wallpaper" ? 3 : appGrid ? 6 : 4
  // When it opened: rows and tiles arrive one after another only right after opening.
  property real openedAt: 0
  // Last keystroke: rows that slide under a still pointer (scrolling, typing) must not
  // steal the selection from the keyboard; only a moving pointer selects.
  property real keyedAt: 0
  onQueryChanged: keyedAt = Date.now()
  function hoverSelect(i) { if (Date.now() - keyedAt > 350) select(i) }
  // The audio device picked by hand ("" = none yet: the one in use). Devices come and go
  // while the list is open, so the selection follows the device, not its place in the list.
  property string deviceKey: ""
  function select(i) {
    selected = i
    deviceKey = (items[i] || {}).key || ""
  }
  function selectDevice() {
    let i = deviceKey ? items.findIndex(d => d.key === deviceKey) : -1
    if (i < 0) { deviceKey = ""; i = items.findIndex(d => d.current) }
    selected = Math.max(0, i)
  }
  // Audio devices are read only in that mode: they change whenever any app starts or stops
  // playing, which must not rebuild the other lists.
  readonly property bool audioMode: mode === "audio"
  readonly property var items: buildItems(mode, query, themes, wallpapers, clips, emojis, Apps.all, currentTheme, currentWallpaper,
                                          audioMode ? Audio.sinks : [], audioMode ? Audio.sources : [],
                                          audioMode ? Audio.outputDevice : null, audioMode ? Audio.source : null,
                                          audioMode ? Audio.failed : [])

  readonly property var titles: ({
    apps: "Apps", menu: "HyprAzur", power: "Power", theme: "Themes", wallpaper: "Wallpapers",
    emoji: "Emoji", clipboard: "Clipboard", capture: "Capture", toggles: "Toggles", audio: "Audio devices"
  })

  property string onScreen: ""
  OverlayLifecycle {
    id: lifecycle
    open: root.open
    onOpened: wasClosing => {
      if (!wasClosing) root.onScreen = ShellState.targetScreenName()
      root.backStack = []
      root.openedAt = Date.now()
      root.keyedAt = root.openedAt      // rows appearing under a still pointer don't select
      root.reset()
    }
  }
  onModeChanged: if (open) { keyedAt = Date.now(); reset() }
  onItemsChanged: {
    if (mode === "audio") {
      keyedAt = Date.now()              // rebuilt rows under a still pointer don't select
      selectDevice()
    } else if (selected >= items.length) selected = Math.max(0, items.length - 1)
  }

  function reset() {
    query = ""
    selected = 0
    deviceKey = ""
    if (mode === "theme") Themes.refresh()
    else if (mode === "wallpaper") Wallpapers.refresh()
    else if (mode === "clipboard") loadClips()
    else if (mode === "apps") Apps.syncGames()
    // Coming from the menu, `items` is still the menu's: onItemsChanged selects once it isn't.
    else if (mode === "audio") selectDevice()
  }

  // ---------------------------------------------------------------- data --

  // A Process ignores `running = true` while it's already running, so each of these
  // remembers a request that came in meanwhile and runs it once the current one exits.
  property bool _clipsAgain: false
  function loadClips() {
    if (clipProc.running) { _clipsAgain = true; return }
    clipProc.running = true
  }
  Process {
    id: clipProc
    command: ["cliphist", "list"]
    stdout: StdioCollector {
      onStreamFinished: {
        root.clips = text.split("\n").filter(l => l).slice(0, 200)
        const ids = root.clips.filter(c => c.includes("\t[[ binary data")).map(c => c.split("\t")[0]).filter(id => /^\d+$/.test(id)).slice(0, 40)
        root.decodeThumbs(ids)
      }
    }
    onRunningChanged: if (!running && root._clipsAgain) { root._clipsAgain = false; Qt.callLater(root.loadClips) }
  }
  // Pictures in the history, decoded once into a private folder that's gone at logout.
  readonly property string thumbDir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/hyprazur-clipboard"
  property int thumbsReady: 0
  property var _thumbNext: null
  function decodeThumbs(ids) {
    const command = ["sh", "-c", 'mkdir -p "$1" && chmod 700 "$1" && cd "$1" && shift && for id; do [ -s "$id.png" ] || cliphist decode "$id" > "$id.png"; done', "sh", root.thumbDir].concat(ids)
    if (thumbProc.running) { _thumbNext = command; return }
    thumbProc.command = command
    thumbProc.running = true
  }
  Process {
    id: thumbProc
    onExited: root.thumbsReady++
    onRunningChanged: {
      if (running || root._thumbNext === null) return
      const next = root._thumbNext
      root._thumbNext = null
      Qt.callLater(() => { thumbProc.command = next; thumbProc.running = true })
    }
  }
  // Delete forgets the selected copy (cliphist matches the whole listed line).
  // Deletes queue up, so pressing Delete twice quickly forgets both.
  property var _forgetQueue: []
  property bool _forgetting: false     // (Process.running turns true only once it has started)
  function forgetClip(line) {
    const id = line.split("\t")[0]
    if (!/^\d+$/.test(id)) return
    _forgetQueue = _forgetQueue.concat([id])
    if (!_forgetting) _forgetNext()
  }
  function _forgetNext() {
    if (!_forgetQueue.length) { _forgetting = false; loadClips(); return }
    _forgetting = true
    const id = _forgetQueue[0]
    _forgetQueue = _forgetQueue.slice(1)
    forgetProc.command = ["sh", "-c", 'cliphist list | grep -m1 "^$1	" | cliphist delete; rm -f "$2/$1.png"', "sh", id, root.thumbDir]
    forgetProc.running = true
  }
  Process { id: forgetProc; onRunningChanged: if (!running) Qt.callLater(root._forgetNext) }
  FileView {
    path: Quickshell.shellDir + "/assets/emoji.json"
    onLoaded: { try { root.emojis = JSON.parse(text()) } catch (e) { root.emojis = [] } }
  }

  // --------------------------------------------------------------- items --

  function matches(text, q) {
    return !q || text.toLowerCase().includes(q)
  }

  // Arithmetic without eval: numbers, + - * / % ^, parentheses. null if it isn't a sum.
  function calculate(text) {
    const src = text.trim().replace(/^=/, "").replace(/,/g, ".").replace(/×/g, "*").replace(/÷/g, "/")
    if (!/^[\d\s.+\-*\/%^()]+$/.test(src) || !/\d/.test(src) || !/[+\-*\/%^]/.test(src.replace(/^\s*-/, ""))) return null
    const tokens = src.match(/\d*\.?\d+|[+\-*\/%^()]/g) || []
    let pos = 0
    const peek = () => tokens[pos]
    const take = () => tokens[pos++]
    function primary() {
      const t = take()
      if (t === "(") { const v = sum(); if (take() !== ")") throw "paren"; return v }
      if (t === "-") return -primary()
      if (t === "+") return primary()
      const n = parseFloat(t)
      if (isNaN(n)) throw "number"
      return n
    }
    function power() {
      const b = primary()
      if (peek() !== "^") return b
      take()
      return Math.pow(b, power())
    }
    function product() {
      let v = power()
      while (peek() === "*" || peek() === "/" || peek() === "%") {
        const op = take(), r = power()
        v = op === "*" ? v * r : op === "/" ? v / r : v % r
      }
      return v
    }
    function sum() {
      let v = product()
      while (peek() === "+" || peek() === "-") v = take() === "+" ? v + product() : v - product()
      return v
    }
    try {
      const v = sum()
      if (pos !== tokens.length || !isFinite(v)) return null
      return Math.round(v * 1e10) / 1e10
    } catch (e) {
      return null
    }
  }

  function pretty(name) {
    return name.split(/[-_]/).map(w => w.charAt(0).toUpperCase() + w.slice(1)).join(" ")
  }

  function capture(what) {
    // Give the launcher time to fade out so it isn't in the shot.
    return () => Cli.sh(`sleep 0.3; "${Paths.cli}" capture ${what}`)
  }

  // Outputs, then inputs; the one in use is marked. Picking one switches to it.
  function audioItems(sinks, sources, output, input, failed) {
    const kind = n => /bluez/i.test(n.name || "") ? "Bluetooth" : /hdmi|displayport/i.test(n.name || "") ? "Display" : /usb/i.test(n.name || "") ? "USB" : ""
    const sub = (what, n, cur) => [what, kind(n), cur ? "in use" : ""].filter(s => s).join("  ·  ")
    return sinks.map(n => ({
      key: "output:" + n.name,
      title: Audio.nodeName(n) + (Audio.eqEnabled && n === output ? "  ·  EQ" : ""),
      subtitle: sub("Output", n, n === output),
      icon: /bluez/i.test(n.name || "") ? "󰋋" : /hdmi|displayport/i.test(n.name || "") ? "󰡁" : "󰓃",
      current: n === output,
      keepOpen: true,
      run: () => Audio.setDefaultSink(n)
    })).concat(sources.map(n => ({
      key: "input:" + n.name,
      title: Audio.nodeName(n),
      subtitle: sub("Input", n, n === input),
      icon: /bluez/i.test(n.name || "") ? "󰋎" : "󰍬",
      current: n === input,
      keepOpen: true,
      run: () => Audio.setDefaultSource(n)
    }))).concat(failed.map(d => ({
      title: d.name,
      subtitle: (d.output ? "Output" : "Input") + "  ·  " + Audio.failedText,
      icon: "󰀦",
      run: () => ShellState.openSettings("sound")
    })))
  }

  function buildItems(mode, query, themes, wallpapers, clips, emojis, apps, currentTheme, currentWallpaper, sinks, sources, output, input, failed) {
    const q = query.trim().toLowerCase()
    let list = []

    if (mode === "apps") {
      if (q.startsWith(">")) {
        const cmd = query.trim().slice(1).trim()
        return cmd ? [{ title: "Run " + cmd, subtitle: "Run in a terminal", icon: "󰆍", run: () => Cli.term(["sh", "-c", cmd], { hold: true }) }] : []
      }
      // A sum typed into the search (2*(3+4), 15% of things with *0.15, =1/3): the answer first.
      const sum = root.calculate(query)
      const calc = sum === null ? [] : [{
        title: "= " + sum, subtitle: "Enter copies the result", icon: "󰃬",
        run: () => Quickshell.execDetached(["wl-copy", String(sum)])
      }]
      return calc.concat(Apps.search(query).slice(0, q ? 60 : 120).map(e => ({
        title: e.name,
        subtitle: e.genericName || e.comment || "",
        image: Apps.icon(e),
        run: () => Apps.launch(e)
      })))
    }

    if (mode === "menu") {
      list = [
        { title: "System Settings", subtitle: "Appearance, displays, keyboard, shortcuts and more  ·  SUPER + I", icon: "󰒓", run: () => ShellState.openSettings("") },
        { title: "Apps", subtitle: "Search and launch applications", icon: "󰀻", to: "apps" },
        { title: "Web apps", subtitle: "WhatsApp, YouTube, Gmail… as their own apps", icon: "󰖟", run: () => ShellState.openSettings("webapps") },
        { title: "Themes", subtitle: currentTheme ? "Current: " + pretty(currentTheme) : "Change the color theme", icon: "󰏘", to: "theme" },
        { title: "Wallpapers", subtitle: "Pick a background for this theme", icon: "󰸉", to: "wallpaper" },
        { title: "Clipboard history", subtitle: "Paste something you copied earlier", icon: "󰅌", to: "clipboard" },
        { title: "Emoji", subtitle: "Copy an emoji", icon: "󰞅", to: "emoji" },
        { title: "Capture", subtitle: "Screenshots, recording, color picker, OCR", icon: "󰄀", to: "capture" },
        { title: "Toggles", subtitle: "Nightlight, idle lock, do not disturb, gaps", icon: "󰔡", to: "toggles" },
        { title: "Audio devices", subtitle: "Switch speakers, headset or microphone  ·  SUPER + CTRL + G", icon: "󰓃", to: "audio" },
        { title: "Keybindings", subtitle: "SUPER + K", icon: "󰌌", run: () => ShellState.toggleCheatsheet(), keepOpen: true },
        { title: "Update system", subtitle: "Packages, AUR and HyprAzur migrations", icon: "󰚰", run: () => Cli.term([Paths.cli, "update"], { hold: true }) },
        { title: "Edit Hyprland config", subtitle: "~/.config/hypr", icon: "󰒓", run: () => Cli.launch(["nautilus", "--new-window", Paths.home + "/.config/hypr"]) },
        { title: "Power", subtitle: "Lock, sleep, log out, restart, shut down", icon: "󰐥", run: () => ShellState.openSession() }
      ]
    } else if (mode === "capture") {
      list = [
        { title: "Screenshot region", subtitle: "PRINT", icon: "󰩭", run: capture("region") },
        { title: "Screenshot screen", subtitle: "SHIFT + PRINT", icon: "󰍹", run: capture("screen") },
        { title: "Screenshot window", subtitle: "CTRL + PRINT", icon: "󰖯", run: capture("window") },
        { title: "Record screen", subtitle: "ALT + PRINT (again to stop)", icon: "󰑋", run: capture("record") },
        { title: "Color picker", subtitle: "SUPER + PRINT", icon: "󰈊", run: capture("color") },
        { title: "Copy text from screen", subtitle: "SUPER + CTRL + PRINT", icon: "󰊄", run: capture("ocr") }
      ]
    } else if (mode === "audio") {
      list = audioItems(sinks, sources, output, input, failed)
    } else if (mode === "toggles") {
      list = [
        { title: "Nightlight", subtitle: "Warmer colors in the evening", icon: "󰖔", run: () => Cli.hyprazur(["toggle", "nightlight"]) },
        { title: "Idle lock", subtitle: "Lock and turn screens off when idle", icon: "󰒲", run: () => Cli.hyprazur(["toggle", "idle"]) },
        { title: Notifs.dnd ? "Turn off do not disturb" : "Do not disturb", subtitle: "Silence notification popups", icon: "󰂛", run: () => Notifs.toggleDnd() },
        { title: "Gaps", subtitle: "Toggle window gaps and rounding", icon: "󰕰", run: () => Cli.hyprazur(["toggle", "gaps"]) },
        { title: "Bar", subtitle: "Show or hide the top bar", icon: "󰍜", run: () => ShellState.barVisible = !ShellState.barVisible }
      ]
    } else if (mode === "power") {
      list = [
        { title: "Lock", icon: "󰌾", run: () => Cli.hyprazur(["power", "lock"]) },
        { title: "Suspend", icon: "󰤄", run: () => Cli.hyprazur(["power", "suspend"]) },
        { title: "Log out", icon: "󰍃", run: () => Cli.hyprazur(["power", "logout"]) },
        { title: "Restart", icon: "󰜉", run: () => Cli.hyprazur(["power", "reboot"]) },
        { title: "Shut down", icon: "󰐥", danger: true, run: () => Cli.hyprazur(["power", "poweroff"]) }
      ].filter(e => e.title !== "Suspend" || Power.canSuspend)
    } else if (mode === "theme") {
      return themes.filter(t => matches(t.name, q)).map(t => ({
        title: pretty(t.name),
        subtitle: t.mode,
        image: t.preview,
        swatches: [t.colors.background, t.colors.foreground, t.colors.accent, t.colors.red, t.colors.green, t.colors.yellow, t.colors.blue, t.colors.magenta],
        current: t.name === currentTheme,
        keepOpen: true,
        run: () => Cli.hyprazur(["theme", "set", t.name])
      }))
    } else if (mode === "wallpaper") {
      return wallpapers.filter(p => matches(p.split("/").pop(), q)).map(p => ({
        title: p.split("/").pop().replace(/\.[^.]+$/, "").replace(/^\d+-/, "").replace(/[-_]/g, " "),
        image: p,
        current: p === currentWallpaper,
        keepOpen: true,
        run: () => Wallpapers.set(p)
      }))
    } else if (mode === "emoji") {
      return emojis.filter(e => !q || e[1].includes(q)).slice(0, 150).map(e => ({
        title: e[1].charAt(0).toUpperCase() + e[1].slice(1),
        emoji: e[0],
        run: () => Quickshell.execDetached(["wl-copy", e[0]])
      }))
    } else if (mode === "clipboard") {
      return clips.filter(c => matches(c, q)).map(c => {
        const tab = c.indexOf("\t")
        const id = c.slice(0, tab)
        const preview = c.slice(tab + 1)
        const isImage = preview.startsWith("[[ binary data")
        return {
          title: isImage ? "Image " + preview.replace(/^\[\[ binary data /, "").replace(/ \]\]$/, "") : preview,
          icon: isImage ? "󰋩" : "󰅍",
          thumb: isImage && root.thumbsReady >= 0 ? root.thumbDir + "/" + id + ".png" : "",
          line: c,
          // cliphist ids are numbers; anything else would end up in a shell command.
          run: () => { if (/^\d+$/.test(id)) Cli.sh(`cliphist decode ${id} | wl-copy`) }
        }
      })
    }
    return list.filter(i => matches(i.title + " " + (i.subtitle || ""), q))
  }

  function activate(index) {
    const item = root.items[index]
    if (!item) return
    if (item.to) {
      root.backStack = root.backStack.concat([root.mode])
      ShellState.launcherMode = item.to
      return
    }
    if (!item.keepOpen) ShellState.launcherOpen = false
    item.run()
  }

  function back() {
    if (root.query) { root.query = ""; return }
    if (root.backStack.length) {
      const prev = root.backStack[root.backStack.length - 1]
      root.backStack = root.backStack.slice(0, -1)
      ShellState.launcherMode = prev
    } else {
      ShellState.launcherOpen = false
    }
  }

  function move(delta) {
    if (!root.items.length) return
    root.select(Math.max(0, Math.min(root.items.length - 1, root.selected + delta)))
  }

  // -------------------------------------------------------------- window --

  // Stays up a moment after closing so it can fade out.
  readonly property bool closing: lifecycle.closing

  LazyLoader {
    active: root.open || root.closing

    PanelWindow {
      id: window
      screen: ShellState.screenNamed(root.onScreen)
      anchors { top: true; bottom: true; left: true; right: true }
      exclusiveZone: -1
      color: "transparent"

      WlrLayershell.namespace: "hyprazur-launcher"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

      // Dimmed backdrop; clicking it closes the launcher.
      Rectangle {
        anchors.fill: parent
        color: Theme.alpha(Theme.backgroundDarker, 0.4)
        opacity: 0
        Component.onCompleted: opacity = Qt.binding(() => root.open ? 1 : 0)
        Behavior on opacity { NumberAnimation { duration: root.open ? Theme.anim : Theme.animExit } }
        MouseArea {
          anchors.fill: parent
          onClicked: ShellState.launcherOpen = false
        }
      }

      Card {
        id: card
        shadow: true
        anchors.centerIn: parent
        // Scales with the screen (an ultrawide gets a roomier launcher), within sensible limits.
        width: Math.min(parent.width - 80, root.mode === "theme" || root.mode === "wallpaper"
                        ? Math.max(980, parent.width * 0.5) : Math.max(700, Math.min(980, parent.width * 0.3)))
        // Lists shrink to their results (and grow back), grids use the full height.
        readonly property real maxHeight: Math.min(parent.height - 120, Math.max(560, parent.height * 0.58))
        height: root.gridMode ? maxHeight : Math.min(maxHeight, Math.max(300, 172 + list.contentHeight))
        Behavior on width { NumberAnimation { duration: Theme.anim; easing.type: Theme.easing } }
        Behavior on height { NumberAnimation { duration: Theme.anim; easing.type: Theme.easing } }
        color: Theme.surfaceStrong
        border.color: Theme.alpha(Theme.accent, 0.25)

        // Swallow clicks so they don't reach the close area.
        MouseArea { anchors.fill: parent }

        scale: 0.96
        opacity: 0
        Component.onCompleted: { scale = Qt.binding(() => root.open ? 1 : 0.97); opacity = Qt.binding(() => root.open ? 1 : 0) }
        Behavior on scale { NumberAnimation { duration: root.open ? Theme.anim : Theme.animExit; easing.type: root.open ? Theme.easingEmphasized : Theme.easingExit; easing.overshoot: Theme.overshoot } }
        Behavior on opacity { NumberAnimation { duration: root.open ? Theme.animFast : Theme.animExit } }

        ColumnLayout {
          anchors.fill: parent
          anchors.margins: Theme.padLg
          spacing: Theme.pad

          RowLayout {
            Layout.fillWidth: true
            spacing: Theme.gap

            StyledText {
              text: (root.backStack.length ? "󰁍  " : "") + (root.titles[root.mode] || "")
              font.pixelSize: Theme.fontLg
              font.weight: Font.Bold
              color: Theme.accent
              MouseArea {
                anchors.fill: parent
                enabled: root.backStack.length > 0
                cursorShape: Qt.PointingHandCursor
                onClicked: root.back()
              }
            }
            Item { Layout.fillWidth: true }
            StyledText {
              text: root.items.length + (root.items.length === 1 ? " item" : " items")
              font.pixelSize: Theme.fontSm
              color: Theme.foregroundDim
            }
          }

          SearchField {
            id: search
            Layout.fillWidth: true
            icon: root.mode === "apps" ? "󰍉" : root.mode === "emoji" ? "󰞅" : "󰈲"
            placeholder: root.mode === "apps" ? "Search apps…   (>command runs it)" : "Type to filter…"
            text: root.query
            input.onTextChanged: { root.query = input.text; root.select(0) }
            Component.onCompleted: input.forceActiveFocus()

            input.Keys.onPressed: event => {
              root.keyedAt = Date.now()
              const k = event.key
              if (k === Qt.Key_Escape) root.back()
              else if (k === Qt.Key_Return || k === Qt.Key_Enter) root.activate(root.selected)
              else if (k === Qt.Key_Down || (k === Qt.Key_Tab && !(event.modifiers & Qt.ShiftModifier))) root.move(root.gridMode ? root.columns : 1)
              else if (k === Qt.Key_Up || k === Qt.Key_Backtab) root.move(root.gridMode ? -root.columns : -1)
              else if (root.gridMode && k === Qt.Key_Right && search.input.cursorPosition === search.input.text.length) root.move(1)
              else if (root.gridMode && k === Qt.Key_Left && search.input.cursorPosition === 0) root.move(-1)
              else if (k === Qt.Key_Delete && root.mode === "clipboard" && root.items[root.selected]) root.forgetClip(root.items[root.selected].line)
              else if (k === Qt.Key_PageDown) root.move(8)
              else if (k === Qt.Key_PageUp) root.move(-8)
              else return
              event.accepted = true
            }
          }

          // List modes.
          ListView {
            id: list
            visible: !root.gridMode
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 2
            model: root.gridMode ? [] : root.items
            currentIndex: root.selected
            highlightMoveDuration: Theme.animFast
            boundsBehavior: Flickable.StopAtBounds
            delegate: LauncherRow {
              id: r
              width: list.width
              selected: index === root.selected
              onHoveredChanged: if (hovered) root.hoverSelect(index)
              onClicked: root.activate(index)
              Arrive { target: r; index: r.index }
            }
          }

          // Grid modes (apps before you type, themes, wallpapers).
          GridView {
            id: grid
            visible: root.gridMode
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            cellWidth: Math.floor(width / root.columns)
            cellHeight: root.appGrid ? 124 : Math.floor(cellWidth * 0.62) + 44
            model: root.gridMode ? root.items : []
            currentIndex: root.selected
            highlightMoveDuration: Theme.animFast
            boundsBehavior: Flickable.StopAtBounds
            delegate: root.appGrid ? appTile : imageTile
          }
          Component {
            id: appTile
            LauncherAppTile {
              id: t
              width: grid.cellWidth
              height: grid.cellHeight
              selected: index === root.selected
              onHoveredChanged: if (hovered) root.hoverSelect(index)
              onClicked: root.activate(index)
              Arrive { target: t; index: t.index }
            }
          }
          Component {
            id: imageTile
            LauncherTile {
              id: t
              width: grid.cellWidth
              height: grid.cellHeight
              selected: index === root.selected
              onHoveredChanged: if (hovered) root.hoverSelect(index)
              onClicked: root.activate(index)
              Arrive { target: t; index: t.index }
            }
          }

          StyledText {
            visible: root.items.length === 0
            Layout.alignment: Qt.AlignHCenter
            text: root.mode === "clipboard" ? "Clipboard history is empty"
                : root.mode === "audio" && !root.query ? "No audio devices found" : "Nothing matches"
            color: Theme.foregroundDim
          }

          // Footer hints.
          RowLayout {
            Layout.fillWidth: true
            spacing: Theme.padLg
            Repeater {
              model: [["↵", root.gridMode && root.mode === "theme" ? "apply" : root.mode === "clipboard" ? "paste" : root.mode === "audio" ? "switch" : "open"], ["↑↓", "move"]]
                .concat(root.mode === "clipboard" ? [["del", "forget"]] : [])
                .concat([["esc", root.backStack.length ? "back" : "close"]])
              RowLayout {
                required property var modelData
                spacing: 6
                Rectangle {
                  implicitWidth: keyText.implicitWidth + 10
                  implicitHeight: 18
                  radius: 4
                  color: Theme.alpha(Theme.foreground, 0.08)
                  StyledText { id: keyText; anchors.centerIn: parent; text: parent.parent.modelData[0]; font.pixelSize: Theme.fontXs }
                }
                StyledText { text: parent.modelData[1]; font.pixelSize: Theme.fontXs; color: Theme.foregroundDim }
              }
            }
          }
        }
      }
    }
  }

  // Fades a row or tile in, a little after the one before it — only right after
  // the launcher opens (not on every keystroke).
  component Arrive: Item {
    id: arrive
    required property Item target
    required property int index
    Component.onCompleted: {
      if (Theme.reduceMotion || Date.now() - root.openedAt > 300 || index > 24) return
      target.opacity = 0
      anim.start()
    }
    SequentialAnimation {
      id: anim
      PauseAnimation { duration: Math.max(0, Math.min(index, 24)) * Theme.stagger }
      NumberAnimation { target: arrive.target; property: "opacity"; to: 1; duration: Theme.anim; easing.type: Theme.easing }
    }
  }

  IpcHandler {
    target: "launcher"
    // An unknown mode would open an empty launcher.
    function open(mode: string): string {
      const modes = ["apps", "menu", "capture", "toggles", "power", "theme", "wallpaper", "emoji", "clipboard", "audio"]
      if (mode && modes.indexOf(mode) < 0) return "unknown mode: " + mode + " (" + modes.join(", ") + ")"
      ShellState.openLauncher(mode || "apps")
      return ""
    }
    function close(): void { ShellState.launcherOpen = false }
  }
}
