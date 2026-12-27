import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Your games (Steam, Lutris, added folders) with per-game low latency and
// workspace, latency options (tearing, direct scanout, VRR), Steam launch
// options and MangoHud.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  readonly property var immediate: Settings.get("gaming.immediate") || []
  readonly property var metrics: Settings.get("gaming.mangohud.metrics") || []
  property var openClasses: []
  property string newClass: ""
  property string mangoLink: ""
  // Launch options for this hardware (core/src/hardware.rs).
  readonly property var hwGaming: hwCli.data && hwCli.data.gaming ? hwCli.data.gaming : ({ rtx: false, launch: "game-performance %command%" })
  readonly property var library: gamesCli.data || ({ games: [], sources: [] })
  readonly property var games: library.games || []
  readonly property var rules: Settings.get("apps.rules") || []
  readonly property var libraries: Settings.get("gaming.libraries") || []
  readonly property var gameClasses: games.map(g => g.class)
  // Tearing entries that aren't one of the games above.
  readonly property var otherImmediate: immediate.filter(c => gameClasses.indexOf(c) < 0)

  function rescan() { gamesCli.run() }
  // The scan reads the saved settings: wait until a change to them is written.
  property bool _rescanSaved: false
  function rescanSaved() { _rescanSaved = true }
  function _saved() {
    if (!_rescanSaved || ["gaming.libraries", "gaming.classes"].some(k => k in Config.pending)) return
    _rescanSaved = false
    rescan()
  }
  Connections { target: Settings; function onRevisionChanged() { Qt.callLater(page._saved) } }
  Component.onCompleted: { rescan(); clientsCli.run(); hwCli.run() }

  function escapeClass(c) { return "^" + c.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + "$" }
  function setLowLatency(g, on) {
    setImmediate(immediate.filter(c => c !== g.class).concat(on ? [g.class] : []))
  }
  function ruleFor(g) { return rules.find(r => r.id === "game:" + g.id) || null }
  function setWorkspace(g, ws) {
    const others = rules.filter(r => r.id !== "game:" + g.id)
    Settings.set("apps.rules", ws ? others.concat([{ id: "game:" + g.id, name: g.name, match: "^(" + g.class + ")$", workspace: ws, silent: false }]) : others)
  }
  // The game's window turned out to have another class: remember it and carry over its settings.
  function fixClass(g, cls) {
    const fixes = Object.assign({}, Settings.get("gaming.classes") || {})
    const next = page.escapeClass(cls)
    fixes[g.id] = next
    Settings.set("gaming.classes", fixes)
    if (immediate.indexOf(g.class) >= 0) setImmediate(immediate.map(c => c === g.class ? next : c))
    const r = ruleFor(g)
    if (r) Settings.set("apps.rules", rules.map(x => x.id === r.id ? Object.assign({}, x, { match: "^(" + next + ")$" }) : x))
    rescanSaved()
  }

  CliJson {
    id: clientsCli
    command: ["hyprctl", "clients", "-j"]
    onLoaded: data => page.openClasses = [...new Set(data.map(c => c.class).filter(c => c && c !== "org.quickshell"))].sort()
  }
  CliJson { id: hwCli; command: [Paths.cli, "hardware", "plan"] }
  CliJson { id: gamesCli; command: [Paths.cli, "settings", "games"] }

  CliErrorBanner { sources: [gamesCli, hwCli] }
  Process {
    id: folderPicker
    command: ["zenity", "--file-selection", "--directory", "--title=A folder with games (a Steam library, a Wine prefix, or one game per subfolder)"]
    stdout: StdioCollector {
      onStreamFinished: {
        const f = text.trim()
        if (f && page.libraries.indexOf(f) < 0) { Settings.set("gaming.libraries", page.libraries.concat([f])); page.rescanSaved() }
      }
    }
  }
  Process {
    id: mangoLinkProc
    command: ["sh", "-c", 'mkdir -p "$HOME/.config/MangoHud" && ln -sfn "$1/MangoHud.conf" "$HOME/.config/MangoHud/MangoHud.conf"', "sh", Paths.currentTheme]
    onExited: mangoProc.running = true
  }
  Process {
    id: mangoProc
    running: true
    command: ["sh", "-c", "f=\"$HOME/.config/MangoHud/MangoHud.conf\"; if [ -L \"$f\" ]; then readlink \"$f\"; elif [ -e \"$f\" ]; then echo own; else echo none; fi"]
    stdout: StdioCollector { onStreamFinished: page.mangoLink = text.trim() }
  }

  function setImmediate(list) {
    Settings.set("gaming.immediate", list)
  }
  function toggleMetric(name, on) {
    const list = metrics.filter(m => m !== name)
    if (on) list.push(name)
    Settings.set("gaming.mangohud.metrics", list)
  }

  SettingsGroup {
    title: "Latency"
    footer: "Tearing lets listed games show frames the moment they're ready (lowest input lag) when fullscreen."

    SwitchRow {
      key: "gaming.performanceAuto"
      title: "Performance mode while a game is fullscreen"
      subtitle: "No blur, shadows or animations until you leave the game. SUPER + SHIFT + G turns it on for good"
    }
    SwitchRow { key: "gaming.tearing"; title: "Allow tearing for listed games" }
    ChoiceRow {
      key: "gaming.directScanout"
      title: "Direct scanout"
      subtitle: "Fullscreen games skip compositing: less latency, more FPS"
      options: [{ value: 0, label: "Off" }, { value: 1, label: "On" }, { value: 2, label: "Games only" }]
    }
    ChoiceRow {
      key: "displays.vrr"
      title: "Variable refresh rate"
      options: [{ value: 0, label: "Off" }, { value: 1, label: "Always" }, { value: 2, label: "Fullscreen apps" }, { value: 3, label: "Fullscreen games" }]
    }
  }

  SettingsGroup {
    title: "Your games"
    help: "Games found in your Steam libraries, Lutris, and the folders below.<br><b>Low latency</b> lets the game tear for the lowest input lag (needs “Allow tearing” above).<br><b>Workspace</b> always opens the game there.<br>Games are recognised by their window name; if a setting doesn't seem to apply, start the game and use <b>⋯ → its window</b>."
    headerExtra: PushButton { text: gamesCli.loading ? "Scanning…" : "Rescan"; enabled: !gamesCli.loading; onClicked: page.rescan() }

    InfoRow { visible: page.games.length === 0; title: gamesCli.loading ? "Looking for games…" : "No games found yet"; value: "" }
    Repeater {
      model: page.games
      SettingsRow {
        id: gameRow
        required property var modelData
        readonly property var rule: page.ruleFor(modelData)
        anchor: "gaming.games"
        title: modelData.name
        // Shown without regex syntax: "(?i:Wow\.exe)" -> "Wow.exe".
        subtitle: modelData.source + "  ·  " + modelData.class.replace(/^\^|\$$/g, "").replace(/^\(\?i:(.*)\)$/, "$1").replace(/\\/g, "")
        resettable: false
        Layout.preferredHeight: 58

        Rectangle {
          Layout.preferredWidth: 92
          Layout.preferredHeight: 43
          radius: Theme.radiusSm
          clip: true
          color: Theme.alpha(Theme.foreground, 0.06)
          Image {
            anchors.fill: parent
            visible: status === Image.Ready
            source: gameRow.modelData.image ? "file://" + gameRow.modelData.image : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize.width: 184
          }
          Glyph { anchors.centerIn: parent; visible: !gameRow.modelData.image; text: "󰊗"; size: 20; color: Theme.foregroundDim }
        }
        ColumnLayout {
          spacing: 2
          Text { text: "Low latency"; color: Theme.foregroundDim; font.family: Theme.fontFamilyUi; font.pixelSize: Theme.fontXs; Layout.alignment: Qt.AlignHCenter }
          StyledSwitch {
            Layout.alignment: Qt.AlignHCenter
            checked: page.immediate.indexOf(gameRow.modelData.class) >= 0
            onToggled: c => page.setLowLatency(gameRow.modelData, c)
          }
        }
        Dropdown {
          implicitWidth: 130
          placeholder: "Workspace"
          options: [{ value: "", label: "Any workspace" }].concat([1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map(n => ({ value: String(n), label: "Workspace " + n })))
          value: gameRow.rule ? String(gameRow.rule.workspace || "") : ""
          onActivated: v => page.setWorkspace(gameRow.modelData, v)
        }
        Dropdown {
          implicitWidth: 34
          placeholder: "⋯"
          popupWidth: 300
          searchable: false
          options: [{ value: "", label: "Its window is…", sublabel: "Start the game, then pick it here" }]
                   .concat(page.openClasses.map(c => ({ value: c, label: c })))
          onActivated: v => { if (v) page.fixClass(gameRow.modelData, v) }
        }
      }
    }
  }

  SettingsGroup {
    title: "Game folders"
    help: "Steam libraries are found on their own (including other drives). Add a folder for games elsewhere: another Steam library, a Wine prefix such as Battle.net's, or any folder with one game per subfolder."
    Repeater {
      model: page.library.sources || []
      SettingsRow {
        required property var modelData
        icon: modelData.kind === "steam" ? "󰓓" : modelData.kind === "lutris" ? "󰊴" : "󰉋"
        iconTint: modelData.kind === "steam" ? Theme.blue : modelData.kind === "lutris" ? Theme.orange : Theme.yellow
        title: modelData.path
        subtitle: (modelData.kind === "steam" ? "Steam library" : modelData.kind === "lutris" ? "Lutris" : "Added folder")
                  + " · " + (modelData.missing ? "not found" : modelData.games + (modelData.games === 1 ? " game" : " games"))
        resettable: false
        PushButton {
          visible: page.libraries.indexOf(modelData.path) >= 0
          text: "Remove"
          destructive: true
          onClicked: { Settings.set("gaming.libraries", page.libraries.filter(p => p !== modelData.path)); page.rescanSaved() }
        }
      }
    }
    ButtonRow {
      anchor: "gaming.libraries"
      title: "Add a folder"
      subtitle: "e.g. your Battle.net prefix or a drive with games"
      buttonText: "Choose…"
      onPressed: folderPicker.running = true
    }
  }

  SettingsGroup {
    title: "Other windows that may tear"
    footer: "Window classes (regular expressions allowed), for games not listed above."

    Repeater {
      model: page.otherImmediate
      SettingsRow {
        required property string modelData
        anchor: "gaming.immediate"
        title: modelData
        resettable: false
        IconButton { icon: "󰍴"; iconColor: Theme.red; implicitWidth: 28; implicitHeight: 28; onClicked: page.setImmediate(page.immediate.filter(c => c !== modelData)) }
      }
    }
    SettingsRow {
      anchor: "gaming.addGame"
      title: "Add"
      resettable: false
      Dropdown {
        visible: page.openClasses.length > 0
        placeholder: "Open window…"
        options: page.openClasses.map(c => ({ value: c, label: c }))
        onActivated: v => page.newClass = v.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")
      }
      TextField { Layout.preferredWidth: 200; mono: true; placeholder: "window class"; text: page.newClass; onTextChanged: page.newClass = text }
      PushButton {
        text: "Add"
        enabled: page.newClass.trim() !== "" && page.immediate.indexOf(page.newClass.trim()) < 0
        onClicked: { page.setImmediate(page.immediate.concat([page.newClass.trim()])); page.newClass = "" }
      }
    }
  }

  SettingsGroup {
    title: "Steam"
    footer: "Tuned for your " + (page.hwGaming.rtx ? "RTX card" : "hardware") + " (Graphics & Hardware). game-performance switches to the Performance power mode while the game runs" +
            (page.hwGaming.launch.indexOf("dlss-swapper") >= 0 ? "; dlss-swapper uses the newest DLSS" : "") +
            (page.hwGaming.launch.indexOf("prime-run") >= 0 || page.hwGaming.launch.indexOf("DRI_PRIME") >= 0 ? "; the game runs on the dedicated GPU" : "") + "; mangohud shows the overlay."
    ButtonRow {
      title: "Launch options for best performance"
      help: "Paste into a game's Steam Properties → Launch Options. <b>%command%</b> stands for the game itself; the words before it wrap the game. They're picked for this computer: game-performance (CachyOS power mode), dlss-swapper on RTX cards, prime-run on two-GPU laptops."
      subtitle: page.hwGaming.launch
      buttonText: "Copy"
      buttonIcon: "󰆏"
      onPressed: { Quickshell.execDetached(["wl-copy", page.hwGaming.launch]); buttonText = "Copied" }
    }
    ButtonRow {
      title: "With the MangoHud overlay"
      help: "MangoHud draws an overlay in the game with FPS, frame times, temperatures and load. Its look is set below."
      subtitle: page.hwGaming.launch.replace("%command%", "mangohud %command%")
      buttonText: "Copy"
      buttonIcon: "󰆏"
      onPressed: { Quickshell.execDetached(["wl-copy", page.hwGaming.launch.replace("%command%", "mangohud %command%")]); buttonText = "Copied" }
    }
  }

  SettingsGroup {
    title: "MangoHud overlay"
    footer: page.mangoLink.indexOf("hyprazur") >= 0 ? "Colors follow the theme." : page.mangoLink === "own" ? "~/.config/MangoHud/MangoHud.conf is your own file, so these settings don't apply to it." : ""

    ButtonRow {
      visible: page.mangoLink === "none"
      title: "Use HyprAzur's MangoHud style"
      subtitle: "Theme colors and the options below"
      buttonText: "Use"
      primary: true
      onPressed: mangoLinkProc.running = true
    }
    ChoiceRow {
      key: "gaming.mangohud.position"
      title: "Position"
      options: ["top-left", "top-center", "top-right", "bottom-left", "bottom-right"].map(p => ({ value: p, label: p.replace("-", " ").replace(/^./, c => c.toUpperCase()) }))
    }
    SliderRow { key: "gaming.mangohud.fontSize"; title: "Text size" }
    SliderRow { key: "gaming.mangohud.alpha"; title: "Background"; percent: true }
    TextRow { key: "gaming.mangohud.toggleKey"; title: "Show/hide key"; mono: true; fieldWidth: 160 }
    SliderRow { key: "gaming.mangohud.fpsLimit"; title: "FPS limit"; format: v => v === 0 ? "Off" : v + " fps" }
  }

  SettingsGroup {
    title: "Overlay shows"
    Repeater {
      model: [
        ["fps", "Frames per second"], ["frametime", "Frame time"], ["frame_timing", "Frame time graph"],
        ["gpu_stats", "GPU load"], ["gpu_temp", "GPU temperature"], ["gpu_power", "GPU power"], ["vram", "Video memory"],
        ["cpu_stats", "CPU load"], ["cpu_temp", "CPU temperature"], ["ram", "Memory"],
        ["resolution", "Resolution"], ["engine_version", "Graphics API"], ["wine", "Wine / Proton version"], ["time", "Clock"]
      ]
      SwitchRow {
        required property var modelData
        anchor: "gaming.mangohud.metrics"
        title: modelData[1]
        checked: page.metrics.indexOf(modelData[0]) >= 0
        onToggled: c => page.toggleMetric(modelData[0], c)
      }
    }
  }

  SettingsGroup {
    ButtonRow {
      title: "Gaming packages"
      subtitle: "Steam, Proton, gamescope, MangoHud (cachyos-gaming-meta). Opens a terminal; asks for your password."
      buttonText: "Install…"
      onPressed: Cli.term([Paths.root + "/system/apply.sh", "--only", "gaming"], { hold: true })
    }
  }
}
