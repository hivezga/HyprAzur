import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import qs.Commons
import qs.Components
import qs.Services

// Power mode (power-profiles-daemon; see System Settings > Power for what it changes) and session actions.
ColumnLayout {
  id: root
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
  // Log out, restart and shut down ask for a second press, like the session menu.
  property string armed: ""
  property string hint: ""
  Timer { id: disarm; interval: 3000; onTriggered: root.armed = "" }
  RowLayout {
    id: actions
    Layout.fillWidth: true
    spacing: 6
    Repeater {
      model: [
        { icon: "󰌾", cmd: "lock", label: "Lock", tint: Theme.foreground },
        { icon: "󰤄", cmd: "suspend", label: "Sleep", tint: Theme.foreground },
        { icon: "󰍃", cmd: "logout", label: "Log out", tint: Theme.foreground, confirm: true },
        { icon: "󰜉", cmd: "reboot", label: "Restart", tint: Theme.yellow, confirm: true },
        { icon: "󰐥", cmd: "poweroff", label: "Shut down", tint: Theme.red, confirm: true }
      ].filter(b => b.cmd !== "suspend" || Power.canSuspend)
      IconButton {
        required property var modelData
        readonly property bool isArmed: root.armed === modelData.cmd
        Layout.fillWidth: true
        implicitHeight: 44
        radius: Theme.radius
        color: isArmed ? Theme.alpha(modelData.tint, 0.22) : Theme.alpha(Theme.foreground, 0.05)
        icon: modelData.icon
        iconColor: modelData.tint
        iconSize: 20
        onClicked: {
          if (modelData.confirm && !isArmed) { root.armed = modelData.cmd; disarm.restart(); return }
          root.armed = ""
          ShellState.panel = ""
          Cli.hyprazur(["power", modelData.cmd])
        }
        onHoveredChanged: root.hint = hovered ? modelData.label : (root.hint === modelData.label ? "" : root.hint)
      }
    }
  }
  StyledText {
    Layout.fillWidth: true
    horizontalAlignment: Text.AlignHCenter
    text: root.armed ? "Press again to " + ({ logout: "log out", reboot: "restart", poweroff: "shut down" })[root.armed] : root.hint
    color: root.armed ? Theme.foreground : Theme.textMuted
    font.pixelSize: Theme.fontSm
  }
}
