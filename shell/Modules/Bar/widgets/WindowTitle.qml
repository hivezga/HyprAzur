import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets
import qs.Commons
import qs.Components

// Icon + title of the focused window, if it is on this monitor.
Item {
  id: root

  required property string monitorName
  property int maxWidth: 500
  readonly property var window: Hyprland.activeToplevel
  readonly property bool shown: window !== null && window.monitor !== null && window.monitor.name === monitorName && (window.title || "") !== ""
  readonly property string appClass: shown && window.lastIpcObject ? (window.lastIpcObject.class || "") : ""

  implicitWidth: shown ? row.implicitWidth + 8 : 0
  implicitHeight: 28
  clip: true
  opacity: shown ? 1 : 0
  Behavior on opacity { NumberAnimation { duration: Theme.anim } }

  Row {
    id: row
    anchors.verticalCenter: parent.verticalCenter
    x: 4
    spacing: 8

    IconImage {
      anchors.verticalCenter: parent.verticalCenter
      implicitSize: 16
      source: root.appClass ? Quickshell.iconPath(DesktopEntries.heuristicLookup(root.appClass)?.icon ?? root.appClass.toLowerCase(), true) : ""
      visible: source != ""
    }

    StyledText {
      anchors.verticalCenter: parent.verticalCenter
      width: Math.min(implicitWidth, root.maxWidth - 32)
      text: root.shown ? root.window.title : ""
      color: Theme.foregroundDim
      font.pixelSize: Theme.fontSm
    }
  }
}
