import QtQuick
import Quickshell
import QtQuick.Layouts
import qs.Commons
import qs.Components
import qs.Services
import "../Notifications"

// Notification history with do-not-disturb and clear-all.
ColumnLayout {
  spacing: Theme.pad

  PanelHeader {
    icon: Notifs.dnd ? "󰂛" : "󰂚"
    title: "Notifications"
  }

  RowLayout {
    Layout.fillWidth: true
    StyledText { Layout.fillWidth: true; text: "Do not disturb"; color: Theme.foregroundDim }
    StyledSwitch { checked: Notifs.dnd; onToggled: Notifs.toggleDnd() }
  }

  ColumnLayout {
    Layout.fillWidth: true
    Layout.topMargin: 24
    Layout.bottomMargin: 24
    visible: Notifs.count === 0
    spacing: 6
    Glyph { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; text: "󰂜"; size: 36; color: Theme.iconMuted }
    StyledText { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; text: "You're all caught up"; color: Theme.foregroundDim }
  }

  Repeater {
    model: ScriptModel { values: Notifs.history }
    NotificationCard {
      required property var modelData
      notification: modelData
      Layout.fillWidth: true
    }
  }

  HoverButton {
    Layout.fillWidth: true
    visible: Notifs.count > 0
    implicitHeight: 34
    color: hovered ? Theme.alpha(Theme.red, 0.14) : Theme.alpha(Theme.foreground, 0.05)
    onClicked: Notifs.dismissAll()
    StyledText { anchors.centerIn: parent; text: "󰎟  Clear all"; font.pixelSize: Theme.fontSm }
  }
}
