import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Low latency (tearing, direct scanout, VRR), Steam launch options and MangoHud.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  readonly property var immediate: Settings.get("gaming.immediate") || []
  readonly property var metrics: Settings.get("gaming.mangohud.metrics") || []
  property var openClasses: []
  property string newClass: ""
  property string mangoLink: ""

  Process {
    running: true
    command: ["hyprctl", "clients", "-j"]
    stdout: StdioCollector {
      onStreamFinished: {
        try { page.openClasses = [...new Set(JSON.parse(text).map(c => c.class).filter(c => c && c !== "org.quickshell"))].sort() } catch (e) {}
      }
    }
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
    title: "Games that may tear"
    footer: "Window classes (regular expressions allowed). Steam games are steam_app_&lt;id&gt;."

    Repeater {
      model: page.immediate
      SettingsRow {
        required property string modelData
        required property int index
        anchor: "gaming.immediate"
        title: modelData
        resettable: false
        IconButton { icon: "󰍴"; iconColor: Theme.red; implicitWidth: 28; implicitHeight: 28; onClicked: page.setImmediate(page.immediate.filter((_, i) => i !== index)) }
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
      TextField { Layout.preferredWidth: 200; mono: true; placeholder: "steam_app_12345"; text: page.newClass; onTextChanged: page.newClass = text }
      PushButton {
        text: "Add"
        enabled: page.newClass.trim() !== "" && page.immediate.indexOf(page.newClass.trim()) < 0
        onClicked: { page.setImmediate(page.immediate.concat([page.newClass.trim()])); page.newClass = "" }
      }
    }
  }

  SettingsGroup {
    title: "Steam"
    footer: "game-performance switches to the Performance power mode while the game runs (CachyOS); mangohud shows the overlay."
    InfoRow {
      title: "Launch options for best performance"
      help: "Paste into a game's Steam Properties → Launch Options. <b>game-performance</b> (CachyOS) switches to the Performance power mode while the game runs and back afterwards; <b>%command%</b> stands for the game itself."
      value: "game-performance %command%"
      mono: true
    }
    ButtonRow {
      title: "With the MangoHud overlay"
      help: "MangoHud draws an overlay in the game with FPS, frame times, temperatures and load. Its look is set below."
      subtitle: "game-performance mangohud %command%"
      buttonText: "Copy"
      buttonIcon: "󰆏"
      onPressed: { Quickshell.execDetached(["wl-copy", "game-performance mangohud %command%"]); buttonText = "Copied" }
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
      onPressed: {
        Quickshell.execDetached(["sh", "-c", `mkdir -p "$HOME/.config/MangoHud" && ln -sfn "${Paths.currentTheme}/MangoHud.conf" "$HOME/.config/MangoHud/MangoHud.conf"`])
        mangoTimer.restart()
      }
      Timer { id: mangoTimer; interval: 400; onTriggered: mangoProc.running = true }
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
