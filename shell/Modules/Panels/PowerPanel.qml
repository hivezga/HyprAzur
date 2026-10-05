import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import qs.Commons
import qs.Components
import qs.Services

// Power profile (CachyOS maps these to sched-ext modes) and session actions.
ColumnLayout {
  spacing: Theme.pad

  PanelHeader { icon: "󰓅"; title: "Power" }

  SectionLabel { text: "Profile" }
  Repeater {
    model: [
      { profile: PowerProfile.PowerSaver, icon: "󰌪", label: "Power saver", sub: "Quieter, cooler, lower clocks" },
      { profile: PowerProfile.Balanced, icon: "󰾅", label: "Balanced", sub: "The everyday default" },
      { profile: PowerProfile.Performance, icon: "󰓅", label: "Performance", sub: "Max clocks; sched-ext gaming mode" }
    ]
    DeviceRow {
      required property var modelData
      visible: modelData.profile !== PowerProfile.Performance || PowerProfiles.hasPerformanceProfile
      icon: modelData.icon
      label: modelData.label
      sublabel: modelData.sub
      current: PowerProfiles.profile === modelData.profile
      onClicked: PowerProfiles.profile = modelData.profile
    }
  }

  SectionLabel { text: "Session"; Layout.topMargin: 4 }
  RowLayout {
    Layout.fillWidth: true
    spacing: 6
    Repeater {
      model: [["󰌾", "lock", Theme.foreground], ["󰤄", "suspend", Theme.foreground], ["󰍃", "logout", Theme.foreground], ["󰜉", "reboot", Theme.yellow], ["󰐥", "poweroff", Theme.red]]
      IconButton {
        required property var modelData
        Layout.fillWidth: true
        implicitHeight: 44
        radius: Theme.radius
        color: hovered ? Theme.surfaceHover : Theme.alpha(Theme.foreground, 0.05)
        icon: modelData[0]
        iconColor: modelData[2]
        iconSize: 20
        onClicked: { ShellState.panel = ""; Cli.hyprazur(["power", modelData[1]]) }
      }
    }
  }
}
