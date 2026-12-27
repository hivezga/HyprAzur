import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets
import qs.Commons
import qs.Components
import ".."

// Icon + title of the focused window, if it is on this monitor.
// In a vertical bar only the icon shows; hover it for the title.
Item {
  id: root

  property var bar: null
  readonly property bool vertical: bar ? bar.vertical : false
  readonly property string monitorName: bar ? bar.monitorName : ""
  // Room for the title: about a quarter of the bar's length.
  readonly property int maxWidth: bar ? Math.max(120, Math.min(560, bar.width / 4)) : 400
  readonly property var window: Hyprland.activeToplevel
  readonly property bool shown: window !== null && window.monitor !== null && window.monitor.name === monitorName && (window.title || "") !== ""
  // The Wayland app id is there as soon as the window opens; Hyprland's IPC object only
  // gets the class after a toplevel refresh (otherwise windows opened later had no icon).
  readonly property string appClass: !shown ? "" : (window.wayland?.appId || window.lastIpcObject?.class || "")
  // Re-evaluated when apps are added or removed (a new web app's icon shows right away).
  readonly property string iconSource: appClass && DesktopEntries.applications.values.length >= 0
    ? Quickshell.iconPath(DesktopEntries.heuristicLookup(appClass)?.icon ?? appClass.toLowerCase(), true) : ""

  implicitWidth: vertical ? (bar ? bar.inner : 28) : (shown ? row.implicitWidth + 8 : 0)
  implicitHeight: (bar ? bar.inner : 28)
  clip: true

  Row {
    id: row
    anchors.verticalCenter: parent.verticalCenter
    x: root.vertical ? (root.width - icon.width) / 2 : 4
    spacing: 8

    IconImage {
      id: icon
      anchors.verticalCenter: parent.verticalCenter
      implicitSize: 16
      source: root.iconSource
      visible: source != ""
    }
    Glyph {
      visible: root.vertical && root.iconSource === ""
      anchors.verticalCenter: parent.verticalCenter
      text: "󰖯"
      size: Theme.fontMd
      color: Theme.foregroundDim
    }

    StyledText {
      visible: !root.vertical
      anchors.verticalCenter: parent.verticalCenter
      width: Math.min(implicitWidth, root.maxWidth - 32)
      text: root.shown ? root.window.title : ""
      color: Theme.foregroundDim
      font.pixelSize: Theme.fontSm
    }
  }
  BarTooltip { bar: root.bar; active: root.vertical; text: root.shown ? Markup.plain(root.window.title) : "" }
}
