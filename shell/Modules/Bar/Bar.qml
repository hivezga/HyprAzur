import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Services
import "modules.js" as Modules

// One bar per monitor (System Settings > Bar picks which monitors), on any screen
// edge. Its modules sit in three zones — start, center, end — from bar.layout.
// If none of the chosen monitors is connected (a laptop off its dock), every screen gets a
// bar rather than none.
Variants {
  readonly property var chosen: Quickshell.screens.filter(s => (Config.bar.monitors || []).indexOf(s.name) >= 0)
  model: chosen.length > 0 ? chosen : Quickshell.screens

  PanelWindow {
    id: bar

    required property ShellScreen modelData
    screen: modelData

    // Read by the modules (BarModule passes this window to each one).
    readonly property string position: Config.bar.position || "top"
    readonly property bool vertical: position === "left" || position === "right"
    readonly property string monitorName: modelData ? modelData.name : ""
    readonly property int thickness: Config.bar.height
    // Size of a module across the bar (28 px in the default 36 px bar): pills follow the bar.
    readonly property int inner: Math.max(18, thickness - 8)
    readonly property int edge: Config.bar.floating ? Config.bar.margin : 0
    // Where the island is, the bar leaves out what that shows, and its middle when it's at the
    // top. Where it isn't now, those modules are in the middle themselves.
    readonly property var layout: {
      const own = Modules.clean(Config.bar.layout)
      return Island.covers(monitorName) ? Modules.withIsland(own, Island.taken(monitorName), position === "top", Object.values(Island.modules)) : own
    }

    visible: ShellState.barVisible && !Island.alone
    anchors {
      top: position !== "bottom"
      bottom: position !== "top"
      left: position !== "right"
      right: position !== "left"
    }
    margins { top: edge; bottom: edge; left: edge; right: edge }
    implicitHeight: vertical ? 0 : thickness
    implicitWidth: vertical ? thickness : 0
    exclusiveZone: thickness
    color: "transparent"

    WlrLayershell.namespace: "hyprazur-bar"
    WlrLayershell.layer: WlrLayer.Top

    Rectangle {
      id: background
      anchors.fill: parent
      radius: Config.bar.floating ? Theme.radiusLg : 0
      color: Theme.surface
      border.width: 1
      border.color: Theme.border

      BarSection {
        bar: bar
        modules: bar.layout.start
        x: bar.vertical ? (parent.width - width) / 2 : 6
        y: bar.vertical ? 6 : (parent.height - height) / 2
      }

      BarSection {
        bar: bar
        modules: bar.layout.center
        anchors.centerIn: parent
      }

      BarSection {
        bar: bar
        modules: bar.layout.end
        x: bar.vertical ? (parent.width - width) / 2 : parent.width - width - 6
        y: bar.vertical ? parent.height - height - 6 : (parent.height - height) / 2
      }
    }
  }
}
