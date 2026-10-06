import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// The top bar: shape, where it shows, clock and widgets.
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

  function toggleMonitor(name, on) {
    const all = Quickshell.screens.map(s => s.name)
    let list = monitors.length ? monitors.slice() : all.slice()
    if (on && list.indexOf(name) < 0) list.push(name)
    if (!on) list = list.filter(n => n !== name)
    if (list.length === 0) return            // keep the bar somewhere
    Settings.set("bar.monitors", list.length === all.length ? null : list)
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
    SwitchRow { key: "bar.floating"; title: "Floating bar"; subtitle: "A rounded island with space around it, instead of edge to edge" }
    SliderRow { key: "bar.height"; title: "Height" }
    SliderRow { key: "bar.margin"; title: "Distance from the screen edge"; visible: !!Settings.get("bar.floating") }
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
  }

  SettingsGroup {
    title: "Contents"

    SegmentedRow {
      key: "bar.workspaceStyle"
      title: "Workspaces"
      options: [{ value: "dots", label: "Dots" }, { value: "numbers", label: "Numbers" }]
    }
    SwitchRow { key: "bar.widgets.windowTitle"; title: "Window title" }
    SwitchRow { key: "bar.widgets.media"; title: "Now playing" }
    SwitchRow { key: "bar.widgets.tray"; title: "System tray" }
    SwitchRow { key: "bar.widgets.caffeine"; title: "Caffeine"; subtitle: "A cup that keeps the screen awake while it's full" }
    SwitchRow { key: "bar.widgets.stats"; title: "System stats"; subtitle: "CPU, memory and GPU load and temperatures" }
  }
}
