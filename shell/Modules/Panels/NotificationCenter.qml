import QtQuick
import Quickshell
import QtQuick.Layouts
import qs.Commons
import qs.Components
import qs.Services
import "../Notifications"

// Notification history with do-not-disturb and clear-all.
ColumnLayout {
  id: center
  spacing: Theme.pad

  PanelHeader {
    icon: Notifs.dnd ? "󰂛" : "󰂚"
    title: "Notifications"
  }

  RowLayout {
    Layout.fillWidth: true
    StyledText { Layout.fillWidth: true; text: "Do not disturb"; color: Theme.foregroundDim }
    StyledSwitch { accessibleName: "Do not disturb"; checked: Notifs.dnd; onToggled: Notifs.toggleDnd() }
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

  // Grouped by app, newest group first; a busy app shows its latest two until expanded.
  readonly property var apps: {
    const out = []
    for (const n of Notifs.history) {
      const app = n.appName || "Notifications"
      if (out.indexOf(app) < 0) out.push(app)
    }
    return out
  }
  property var expanded: ({})

  Repeater {
    model: ScriptModel { values: center.apps }

    ColumnLayout {
      id: group
      required property string modelData
      readonly property var items: Notifs.history.filter(n => (n.appName || "Notifications") === modelData)
      readonly property bool open: center.expanded[modelData] === true || items.length <= 2
      Layout.fillWidth: true
      spacing: 6

      RowLayout {
        Layout.fillWidth: true
        visible: group.items.length > 1
        SectionLabel { Layout.fillWidth: true; text: group.modelData + "  ·  " + group.items.length }
        Glyph {
          text: "󰅖"
          size: Theme.fontMd
          color: clearGroup.containsMouse ? Theme.red : Theme.foregroundDim
          MouseArea {
            id: clearGroup
            anchors.fill: parent
            anchors.margins: -4
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: { for (const n of group.items.slice()) Notifs.dismiss(n) }
          }
        }
      }

      Repeater {
        model: ScriptModel { values: group.open ? group.items : group.items.slice(0, 2) }
        NotificationCard {
          required property var modelData
          notification: modelData
          Layout.fillWidth: true
        }
      }

      HoverButton {
        Layout.fillWidth: true
        visible: group.items.length > 2
        implicitHeight: 28
        color: Theme.alpha(Theme.foreground, 0.04)
        onClicked: {
          const e = Object.assign({}, center.expanded)
          e[group.modelData] = !group.open
          center.expanded = e
        }
        StyledText {
          anchors.centerIn: parent
          text: group.open ? "Show less" : "Show " + (group.items.length - 2) + " more from " + group.modelData
          font.pixelSize: Theme.fontSm
          color: Theme.foregroundDim
        }
      }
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
