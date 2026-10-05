import QtQuick
import qs.Commons
import qs.Components
import qs.Services

// Notification center toggle with unread count; right click = do not disturb.
IconButton {
  icon: Notifs.dnd ? "󰂛" : Notifs.count > 0 ? "󰂚" : "󰂜"
  iconColor: Notifs.dnd ? Theme.foregroundDim : Notifs.count > 0 ? Theme.yellow : Theme.foreground
  active: ShellState.panel === "notifications"
  implicitWidth: 30; implicitHeight: 28
  onClicked: ShellState.togglePanel("notifications")
  onRightClicked: Notifs.toggleDnd()

  Rectangle {
    visible: Notifs.count > 0 && !Notifs.dnd
    anchors.top: parent.top
    anchors.right: parent.right
    anchors.topMargin: 2
    anchors.rightMargin: 1
    width: Math.max(14, badge.implicitWidth + 6)
    height: 14
    radius: 7
    color: Theme.accent
    StyledText {
      id: badge
      anchors.centerIn: parent
      text: Notifs.count > 9 ? "9+" : Notifs.count
      font.pixelSize: 9
      font.weight: Font.Bold
      color: Theme.onAccent
    }
  }
}
