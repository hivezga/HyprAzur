import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Commons
import qs.Services

// Notification popups, top-right of the focused monitor, under the bar.
PanelWindow {
  id: root

  screen: Quickshell.screens.find(s => s.name === ShellState.focusedMonitor) || Quickshell.screens[0]
  visible: Notifs.popups.length > 0

  anchors { top: true; right: true }
  margins {
    top: Config.bar.margin + (ShellState.barVisible ? Config.bar.height + Theme.gap : 0)
    right: Config.bar.margin
  }
  implicitWidth: 380
  implicitHeight: Math.max(1, column.implicitHeight)
  exclusiveZone: 0
  color: "transparent"

  WlrLayershell.namespace: "hyprazur-notifications"
  WlrLayershell.layer: WlrLayer.Overlay

  HoverHandler {
    onHoveredChanged: Notifs.hoverHold = hovered
  }

  Column {
    id: column
    width: parent.width
    spacing: Theme.gap

    Repeater {
      model: Notifs.popups

      NotificationCard {
        required property var modelData
        notification: modelData
        popup: true
        width: column.width

        // Slide in from the right.
        NumberAnimation on x { from: 48; to: 0; duration: Theme.anim; easing.type: Theme.easing }
        NumberAnimation on opacity { from: 0; to: 1; duration: Theme.anim }
      }
    }
  }
}
