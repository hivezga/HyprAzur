import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// The bar: where it sits, its shape, which modules it shows and where,
// the menu button's look, the clock, the weather location and the tray.
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  readonly property var monitors: Settings.get("bar.monitors") || []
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
    let list = monitors.length ? monitors.slice() : all.slice()
    if (on && list.indexOf(name) < 0) list.push(name)
    if (!on) list = list.filter(n => n !== name)
    if (list.length === 0) return            // keep the bar somewhere
    Settings.set("bar.monitors", list.length === all.length ? null : list)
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

  Process {
    id: imagePicker
    command: ["zenity", "--file-selection", "--title=Picture for the menu button", "--file-filter=Images | *.png *.svg *.jpg *.jpeg *.webp"]
    stdout: StdioCollector { onStreamFinished: { const f = text.trim(); if (f) Settings.set("bar.logo.image", f) } }
  }

  SettingsGroup {
    title: "Bar"

    SwitchRow {
      anchor: "bar.visible"
      title: "Show the bar"
      subtitle: "Also SUPER + SHIFT + B (stays as you leave it)"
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
        checked: page.monitors.length === 0 || page.monitors.indexOf(modelData.name) >= 0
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
