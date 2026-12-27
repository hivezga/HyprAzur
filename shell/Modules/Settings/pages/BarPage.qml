import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "../rows"
import "../../Bar/modules.js" as Modules

// The bar: where it sits, its shape, which modules it shows and where,
// the menu button's look, the clock, the weather location and the tray.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  readonly property string mode: Settings.get("bar.mode") || "modules"
  readonly property bool island: mode !== "modules"
  readonly property var unused: Modules.unused(Settings.get("bar.layout"))
  readonly property var monitors: Settings.get("bar.monitors") || []
  readonly property bool barEverywhere: !Quickshell.screens.some(s => monitors.indexOf(s.name) >= 0)
  // The keys that show and hide the bar now (Keyboard Shortcuts can change them).
  property string barKeys: ""
  readonly property string clock: Settings.get("bar.clockFormat") || ""
  readonly property var clockPresets: [
    { value: "ddd d MMM   HH:mm", label: "Mon 5 Oct   14:30" },
    { value: "ddd d MMM   h:mm AP", label: "Mon 5 Oct   2:30 PM" },
    { value: "HH:mm", label: "14:30" },
    { value: "h:mm AP", label: "2:30 PM" },
    { value: "dddd d MMMM   HH:mm", label: "Monday 5 October   14:30" },
    { value: "yyyy-MM-dd   HH:mm:ss", label: "2026-10-05   14:30:00" }
  ]
  // Nerd Font symbols for the menu button.
  readonly property var logos: [
    ["", "Hyprland"], ["", "Arch"], ["", "Tux"], ["", "Fedora"], ["", "Debian"],
    ["", "Ubuntu"], ["", "NixOS"], ["", "Gentoo"], ["\u{F003B}", "Apps"], ["\u{F035C}", "Menu"],
    ["\u{F0238}", "Flame"], ["\u{F0463}", "Rocket"], ["\u{F04CE}", "Star"], ["\u{F02D1}", "Heart"], ["\u{F05A9}", "Ghost"]
  ]
  readonly property var hiddenTray: Settings.get("bar.tray.hidden") || []
  readonly property var weatherLoc: Settings.get("weather.location") || {}
  readonly property bool weatherAuto: typeof weatherLoc.lat !== "number"
  property bool pickCity: false
  property var cities: []
  property string cityError: ""

  function toggleMonitor(name, on) {
    const all = Quickshell.screens.map(s => s.name)
    // With none of the chosen ones connected, every screen has a bar (Bar.qml).
    let list = monitors.concat(barEverywhere ? all.filter(n => monitors.indexOf(n) < 0) : [])
    if (on && list.indexOf(name) < 0) list.push(name)
    if (!on) list = list.filter(n => n !== name)
    const here = all.filter(n => list.indexOf(n) >= 0)
    if (here.length === 0) return            // keep the bar somewhere
    Settings.set("bar.monitors", here.length === all.length ? null : list)
  }

  function searchCity(q) {
    q = q.trim()
    if (q.length < 2) { cities = []; return }
    cityError = ""
    const xhr = new XMLHttpRequest()
    xhr.onreadystatechange = () => {
      if (xhr.readyState !== XMLHttpRequest.DONE) return
      try { page.cities = JSON.parse(xhr.responseText).results || []; if (!page.cities.length) page.cityError = "No place called “" + q + "”." }
      catch (e) { page.cities = []; page.cityError = "Couldn't search (offline?)" }
    }
    xhr.open("GET", "https://geocoding-api.open-meteo.com/v1/search?count=8&language=en&format=json&name=" + encodeURIComponent(q))
    xhr.send()
  }

  FileView {
    path: Paths.state + "/keybinds.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        const b = (JSON.parse(text()).bindings || []).find(b => b.id === "shell.bar")
        page.barKeys = b && !b.disabled ? b.keys : ""
      } catch (e) { console.warn("BarPage: couldn't read keybinds.json:", e) }
    }
  }
  Process {
    id: imagePicker
    command: ["zenity", "--file-selection", "--title=Picture for the menu button", "--file-filter=Images | *.png *.svg *.jpg *.jpeg *.webp"]
    stdout: StdioCollector { onStreamFinished: { const f = text.trim(); if (f) Settings.set("bar.logo.image", f) } }
  }

  SettingsGroup {
    title: "Bar"

    SegmentedRow {
      key: "bar.mode"
      title: "Use"
      subtitle: page.mode === "island" ? "No bar: workspaces, tray and control center are only a shortcut away (SUPER + K lists them)"
              : page.mode === "both" ? "The island in the bar. What both can show appears once"
              : "The bar with its modules"
      options: [{ value: "modules", label: "Modules" }, { value: "island", label: "Island" }, { value: "both", label: "Both" }]
      // Without a bar, the island shows all it can.
      onChosen: v => { if (v === "island") for (const f of ["media", "clock", "microphone"]) Settings.reset("bar.shared." + f) }
    }
    NavRow {
      visible: page.island
      title: "Island settings"
      subtitle: "How it opens, its cards, AI tools and alerts"
      onClicked: ShellState.openSettings("island")
    }
    SwitchRow {
      anchor: "bar.visible"
      visible: page.mode !== "island"
      title: "Show the bar"
      subtitle: page.barKeys ? "Also " + page.barKeys + " (stays as you leave it)" : "Stays as you leave it"
      checked: ShellState.barVisible
      onToggled: c => ShellState.barVisible = c
    }
    SegmentedRow {
      key: "bar.position"
      title: "Position"
      options: [{ value: "top", label: "Top", icon: "󰁝" }, { value: "bottom", label: "Bottom", icon: "󰁅" },
                { value: "left", label: "Left", icon: "󰁍" }, { value: "right", label: "Right", icon: "󰁔" }]
    }
    SwitchRow { key: "bar.floating"; title: "Floating bar"; subtitle: "A rounded island with space around it, instead of edge to edge" }
    SliderRow { key: "bar.height"; title: "Thickness" }
    SliderRow { key: "bar.margin"; title: "Distance from the screen edge"; visible: !!Settings.get("bar.floating") }
  }

  SettingsGroup {
    title: "Shown by"
    visible: page.mode === "both"
    footer: "Each of these is in only one of the two."

    Repeater {
      model: [
        { key: "bar.shared.media", title: "Now playing", icon: "󰝚", module: "media" },
        { key: "bar.shared.clock", title: "Clock and date", icon: "󰥔", module: "clock" },
        { key: "bar.shared.microphone", title: "Microphone in use", icon: "󰍬", module: "privacy" }
      ]
      SegmentedRow {
        required property var modelData
        key: modelData.key
        icon: modelData.icon
        title: modelData.title
        subtitle: Settings.get(modelData.key) === "bar" && page.unused.indexOf(modelData.module) >= 0
                    ? "Shown nowhere: its module isn't in the bar. Add it under Modules" : ""
        options: [{ value: "island", label: "Island" }, { value: "bar", label: "Bar" }]
      }
    }
  }

  SettingsGroup {
    title: "Modules"
    help: "Each module is one thing in the bar. Modules marked as <i>only while active</i> (now playing, privacy, recording, updates…) take no space until they have something to show."
    headerExtra: PushButton { text: "Reset"; visible: Settings.isSet("bar.layout"); onClicked: Settings.reset("bar.layout") }
    BarLayoutEditor {}
  }

  SettingsGroup {
    title: "Menu button"

    SettingsRow {
      anchor: "bar.logo.icon"
      title: "Symbol"
      key: "bar.logo.icon"
      resettable: true
      Flow {
        Layout.preferredWidth: 360
        spacing: 4
        layoutDirection: Qt.RightToLeft
        Repeater {
          model: page.logos.slice().reverse()
          Rectangle {
            required property var modelData
            readonly property bool current: !Settings.get("bar.logo.image") && Settings.get("bar.logo.icon") === modelData[0]
            width: 30; height: 30
            radius: Theme.radiusSm
            color: current ? Theme.alpha(Theme.accent, 0.25) : symMouse.containsMouse ? Theme.alpha(Theme.foreground, 0.12) : Theme.alpha(Theme.foreground, 0.05)
            border.width: current ? 1 : 0
            border.color: Theme.accent
            Glyph { anchors.centerIn: parent; text: modelData[0]; size: 17; color: Theme[Settings.get("bar.logo.color") || "accent"] || Theme.accent }
            MouseArea {
              id: symMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: { Settings.set("bar.logo.icon", modelData[0]); if (Settings.get("bar.logo.image")) Settings.reset("bar.logo.image") }
            }
          }
        }
      }
    }
    TextRow {
      key: "bar.logo.icon"
      resettable: false
      title: "Or any symbol"
      subtitle: "Paste a Nerd Font glyph (nerdfonts.com/cheat-sheet)"
      fieldWidth: 80
    }
    SettingsRow {
      key: "bar.logo.image"
      title: "Picture"
      subtitle: Settings.get("bar.logo.image") || "Use your own image instead of a symbol"
      PushButton { text: "Choose…"; enabled: !imagePicker.running; onClicked: imagePicker.running = true }
    }
    ChoiceRow {
      key: "bar.logo.color"
      title: "Color"
      visible: !Settings.get("bar.logo.image")
      options: ["accent", "foreground", "red", "orange", "yellow", "green", "cyan", "blue", "magenta"]
        .map(c => ({ value: c, label: c === "accent" ? "Accent" : c === "foreground" ? "Text color" : c.charAt(0).toUpperCase() + c.slice(1) }))
    }
  }

  SettingsGroup {
    title: "Show the bar on"

    Repeater {
      model: Quickshell.screens
      SwitchRow {
        required property var modelData
        anchor: "bar.monitors"
        icon: "󰍹"
        iconTint: Theme.green
        title: modelData.name
        subtitle: (modelData.model || "") + `  ·  ${modelData.width}×${modelData.height}`
        checked: page.barEverywhere || page.monitors.indexOf(modelData.name) >= 0
        onToggled: c => page.toggleMonitor(modelData.name, c)
      }
    }
  }

  SettingsGroup {
    title: "Clock"
    footer: "Custom formats use Qt's date format: d / dd / ddd / dddd day, M / MM / MMM / MMMM month, yyyy year, HH / h hour, mm minutes, ss seconds, AP am/pm."

    ChoiceRow {
      key: "bar.clockFormat"
      title: "Format"
      options: page.clockPresets.concat(page.clockPresets.some(p => p.value === page.clock) ? [] : [{ value: page.clock, label: "Custom" }])
    }
    TextRow {
      anchor: "bar.clockFormat.custom"
      key: "bar.clockFormat"
      resettable: false
      title: "Custom format"
      subtitle: "Preview: " + Qt.formatDateTime(new Date(), page.clock)
      mono: true
    }
    SegmentedRow {
      key: "bar.workspaceStyle"
      title: "Workspaces"
      options: [{ value: "dots", label: "Dots" }, { value: "numbers", label: "Numbers" }]
    }
  }

  SettingsGroup {
    title: "Weather"
    footer: "Forecasts by Open-Meteo (open-meteo.com), free and without an account."

    SegmentedRow {
      anchor: "weather.location"
      help: Settings.spec("weather.location").help
      title: "Location"
      value: page.weatherAuto && !page.pickCity ? "auto" : "city"
      options: [{ value: "auto", label: "Automatic" }, { value: "city", label: "Pick a city" }]
      onChosen: v => {
        if (v === "auto") { page.pickCity = false; Settings.reset("weather.location") }
        else page.pickCity = true
      }
    }
    InfoRow {
      title: page.weatherAuto ? "Detected" : "City"
      value: Weather.place.name || (page.weatherAuto ? "Detected when the weather first loads" : page.weatherLoc.name || "")
    }
    SettingsRow {
      visible: page.pickCity || !page.weatherAuto
      title: "Search"
      resettable: false
      TextField {
        Layout.preferredWidth: 260
        placeholder: "City name, then Enter"
        onCommitted: t => page.searchCity(t)
      }
    }
    Repeater {
      model: page.cities
      SettingsRow {
        required property var modelData
        icon: "󰍎"
        iconTint: Theme.blue
        title: modelData.name
        subtitle: [modelData.admin1, modelData.country].filter(x => x).join(", ")
        resettable: false
        clickable: true
        onClicked: {
          Settings.set("weather.location", { name: [modelData.name, modelData.country_code].filter(x => x).join(", "), lat: modelData.latitude, lon: modelData.longitude })
          page.cities = []
          page.pickCity = false
        }
        Glyph { text: "󰐕"; color: Theme.accent; size: Theme.fontLg }
      }
    }
    InfoRow { visible: page.cityError !== ""; title: page.cityError; value: "" }
    SegmentedRow {
      key: "weather.units"
      title: "Units"
      options: [{ value: "celsius", label: "°C" }, { value: "fahrenheit", label: "°F" }]
    }
  }

  SettingsGroup {
    title: "System tray"
    footer: "Right-click a tray icon in the bar to hide it; hidden icons wait behind the arrow at the end of the tray."
    InfoRow { visible: page.hiddenTray.length === 0; title: "No hidden icons"; value: "" }
    Repeater {
      model: page.hiddenTray
      SettingsRow {
        required property string modelData
        anchor: "bar.tray.hidden"
        title: modelData
        resettable: false
        PushButton { text: "Show"; onClicked: Settings.set("bar.tray.hidden", page.hiddenTray.filter(k => k !== modelData)) }
      }
    }
  }
}
