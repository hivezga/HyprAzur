import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import qs.Commons
import qs.Components
import qs.Services

// Power mode (power-profiles-daemon; see System Settings > Power for what it changes) and session actions.
ColumnLayout {
  spacing: Theme.pad

  PanelHeader { icon: "󰓅"; title: "Power" }

  SectionLabel { text: "Profile" }
  Repeater {
    model: [
      { profile: PowerProfile.PowerSaver, icon: "󰌪", label: "Power saver", sub: "Quieter and cooler; CPU boost off" },
      { profile: PowerProfile.Balanced, icon: "󰾅", label: "Balanced", sub: "The everyday default" },
      { profile: PowerProfile.Performance, icon: "󰓅", label: "Performance", sub: "CPU at top clocks as soon as possible" }
    ]
    DeviceRow {
      required property var modelData
      visible: modelData.profile !== PowerProfile.Performance || Power.hasPerformance
      icon: modelData.icon
      label: modelData.label
      sublabel: modelData.sub
      current: Power.profile === modelData.profile
      onClicked: Power.set(modelData.profile)
    }
  }
  StyledText {
    visible: Power.error !== ""
    Layout.fillWidth: true
    text: Power.error
    wrapMode: Text.Wrap
    color: Theme.orange
    font.pixelSize: Theme.fontSm
  }

  SectionLabel { text: "Session"; Layout.topMargin: 4 }
  RowLayout {
    Layout.fillWidth: true
    spacing: 6
    Repeater {
      model: [["󰌾", "lock", Theme.foreground], ["󰤄", "suspend", Theme.foreground], ["󰍃", "logout", Theme.foreground], ["󰜉", "reboot", Theme.yellow], ["󰐥", "poweroff", Theme.red]]
        .filter(b => b[1] !== "suspend" || Power.canSuspend)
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
