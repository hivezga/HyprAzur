import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Components
import qs.Services
import "../rows"

// Warmer colors in the evening (hyprsunset).
ColumnLayout {
  id: page
  property var nav
  spacing: 22

  readonly property string mode: Settings.get("nightlight.mode")
  readonly property var times: {
    const out = []
    for (let h = 0; h < 24; h++) for (const m of ["00", "30"]) out.push({ value: (h < 10 ? "0" : "") + h + ":" + m, label: (h < 10 ? "0" : "") + h + ":" + m })
    return out
  }

  // Preview warmth while dragging (only when hyprsunset is running).
  Timer {
    id: previewTimer
    interval: 60
    property int value: 0
    onTriggered: Quickshell.execDetached(["hyprctl", "hyprsunset", "temperature", String(value)])
  }
  Connections {
    target: Config
    function onPendingChanged() {
      const v = Config.pending["nightlight.temperature"]
      if (v && page.mode !== "off") { previewTimer.value = v; previewTimer.restart() }
    }
  }

  SettingsGroup {
    SegmentedRow {
      key: "nightlight.mode"
      icon: "󰖔"
      iconTint: Theme.orange
      title: "Night Light"
      options: [{ value: "off", label: "Off" }, { value: "schedule", label: "Scheduled" }, { value: "always", label: "Always on" }]
    }
    SliderRow {
      key: "nightlight.temperature"
      title: "Warmth"
      subtitle: "Lower is warmer"
      visible: page.mode !== "off"
      format: v => v + " K"
    }
    ChoiceRow { key: "nightlight.start"; title: "Turn on at"; options: page.times; visible: page.mode === "schedule"; searchable: false }
    ChoiceRow { key: "nightlight.end"; title: "Turn off at"; options: page.times; visible: page.mode === "schedule"; searchable: false }
    SliderRow { key: "nightlight.maxGamma"; title: "Maximum brightness boost"; visible: page.mode !== "off"; format: v => v + "%" }
  }

  SettingsGroup {
    footer: "SUPER + CTRL + U turns Night Light on or off until the next change or login."
    ButtonRow {
      title: "Turn on or off for now"
      buttonText: "Toggle"
      onPressed: Cli.hyprazur(["toggle", "nightlight"])
    }
  }
}
