import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Services
import "widgets"

// One floating bar per monitor (System Settings > Top Bar picks which monitors).
Variants {
  model: Quickshell.screens.filter(s => !Config.bar.monitors || Config.bar.monitors.length === 0 || Config.bar.monitors.indexOf(s.name) >= 0)

  PanelWindow {
    id: bar

    required property ShellScreen modelData
    screen: modelData

    readonly property int barHeight: Config.bar.height
    readonly property int edge: Config.bar.floating ? Config.bar.margin : 0

    visible: ShellState.barVisible
    anchors { top: true; left: true; right: true }
    margins { top: edge; left: edge; right: edge }
    implicitHeight: barHeight
    exclusiveZone: barHeight
    color: "transparent"

    WlrLayershell.namespace: "hyprazur-bar"
    WlrLayershell.layer: WlrLayer.Top

    Rectangle {
      id: island
      anchors.fill: parent
      radius: Config.bar.floating ? Theme.radiusLg : 0
      color: Theme.surface
      border.width: 1
      border.color: Theme.border

      // Left: logo, workspaces, focused window.
      RowLayout {
        anchors.left: parent.left
        anchors.leftMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6

        Logo {}
        Workspaces { monitorName: bar.modelData ? bar.modelData.name : "" }
        // Optional widgets load only when enabled (System Settings > Top Bar).
        Loader {
          active: Config.bar.widgets.windowTitle
          visible: active
          sourceComponent: WindowTitle {
            monitorName: bar.modelData ? bar.modelData.name : ""
            maxWidth: Math.max(0, island.width / 2 - 420)
          }
        }
      }

      // Center: media and clock.
      RowLayout {
        anchors.centerIn: parent
        spacing: 8

        Loader { active: Config.bar.widgets.media; visible: active && !!item && item.visible; sourceComponent: MediaPill {} }
        Clock {}
      }

      // Right: tray, stats, status icons, notifications, power.
      RowLayout {
        anchors.right: parent.right
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2

        Loader { active: Config.bar.widgets.tray; visible: active && !!item && item.visible; sourceComponent: Tray { barWindow: bar } }
        Loader { active: Config.bar.widgets.stats; visible: active; sourceComponent: SystemStats {} }
        Loader { active: Config.bar.widgets.caffeine; visible: active; sourceComponent: CaffeineButton {} }
        StatusIcons {}
        NotificationBell {}
        PowerButton {}
      }
    }
  }
}
