import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Commons
import qs.Services

// Notification popups on the focused monitor, in the corner picked in
// System Settings > Notifications (under the bar when it's at the top).
PanelWindow {
  id: root

  screen: Quickshell.screens.find(s => s.name === ShellState.focusedMonitor) || Quickshell.screens[0]
  visible: Notifs.popups.length > 0

  readonly property string position: Config.notifications.position || "top-right"
  readonly property bool atTop: position.startsWith("top")
  readonly property bool atLeft: position.endsWith("left")

  anchors { top: atTop; bottom: !atTop; left: atLeft; right: !atLeft }
  margins {
    top: Config.bar.margin + (ShellState.barVisible ? Config.bar.height + Theme.gap : 0)
    bottom: Config.bar.margin + Theme.gap
    left: Config.bar.margin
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

        // Slide in from the screen edge.
        NumberAnimation on x { from: root.atLeft ? -48 : 48; to: 0; duration: Theme.anim; easing.type: Theme.easing }
        NumberAnimation on opacity { from: 0; to: 1; duration: Theme.anim }
      }
    }
  }
}
