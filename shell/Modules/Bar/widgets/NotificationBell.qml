import QtQuick
import qs.Commons
import qs.Components
import qs.Services
import ".."

// Notification center toggle with unread count; right click = do not disturb.
IconButton {
  id: root
  property var bar: null
  icon: Notifs.dnd ? "󰂛" : Notifs.count > 0 ? "󰂚" : "󰂜"
  iconColor: Notifs.dnd ? Theme.foregroundDim : Notifs.count > 0 ? Theme.yellow : Theme.foreground
  active: ShellState.panel === "notifications"
  implicitWidth: (bar ? bar.inner : 28) + 2; implicitHeight: (bar ? bar.inner : 28)
  onClicked: ShellState.togglePanel("notifications")
  onRightClicked: Notifs.toggleDnd()

  Rectangle {
    visible: Notifs.count > 0 && !Notifs.dnd
    anchors.top: parent.top
    anchors.right: parent.right
    anchors.topMargin: 2
    anchors.rightMargin: 1
    width: Math.max(height, badge.implicitWidth + 6)
    height: Math.round(14 * Theme.fontScale)
    radius: height / 2
    color: Theme.accent
    StyledText {
      id: badge
      anchors.centerIn: parent
      text: Notifs.count > 9 ? "9+" : Notifs.count
      font.pixelSize: Math.round(9 * Theme.fontScale)
      font.weight: Font.Bold
      color: Theme.onAccent
    }
  }
  BarTooltip { bar: root.bar; title: Notifs.dnd ? "Do not disturb" : Notifs.count ? Notifs.count + " notifications" : "No notifications"; text: "Right-click: do not disturb " + (Notifs.dnd ? "off" : "on") }
}
