import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

// A menu that opens from a bar module (tray menus, the hidden-icons tray).
// It's its own overlay surface rather than a popup of the bar: Hyprland's focus
// grab only recognises whole surfaces, so this is what lets a click anywhere
// else close it. Placed beside the bar, lined up with the module it came from.
PanelWindow {
  id: win

  property var bar: null
  property Item target: null
  property int gap: 6
  signal dismissed()

  // For the button it opens from. The click that closed it by landing outside may be on that
  // same button: that one doesn't open it again.
  property real closedAt: 0
  function toggle() {
    if (visible) visible = false
    else if (Date.now() - closedAt > 300) visible = true
  }

  visible: false

  readonly property string side: bar ? bar.position : "top"
  readonly property bool sideBar: side === "left" || side === "right"
  property point at: Qt.point(0, 0)        // target's position in the bar window

  function place() { if (target && bar) at = target.mapToItem(bar.contentItem, 0, 0) }
  onVisibleChanged: if (visible) place()

  screen: bar ? bar.screen : null
  color: "transparent"
  exclusiveZone: 0
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.namespace: "hyprazur-panel"
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

  // The bar's exclusive zone already keeps this clear of it: on the bar's side
  // the margin is just the gap; along the bar, centre on the module (on screen).
  readonly property real screenW: screen ? screen.width : 1920
  readonly property real screenH: screen ? screen.height : 1080
  readonly property real edge: bar ? bar.edge : 0
  anchors {
    top: side !== "bottom"
    bottom: side === "bottom"
    left: side !== "right"
    right: side === "right"
  }
  margins {
    top: side === "top" ? gap : side === "bottom" ? 0
         : Math.max(8, Math.min(screenH - implicitHeight - 8, edge + at.y + (target ? target.height : 0) / 2 - implicitHeight / 2))
    bottom: side === "bottom" ? gap : 0
    left: side === "left" ? gap : side === "right" ? 0
          : Math.max(8, Math.min(screenW - implicitWidth - 8, edge + at.x + (target ? target.width : 0) / 2 - implicitWidth / 2))
    right: side === "right" ? gap : 0
  }

  HyprlandFocusGrab {
    active: win.visible
    windows: [win]
    onCleared: { win.closedAt = Date.now(); win.dismissed() }
  }
}
