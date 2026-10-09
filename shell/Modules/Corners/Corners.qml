import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons

// Rounded screen corners (System Settings > Appearance): four tiny black corners on
// each screen, above everything but taking no input. Hidden while a window is
// fullscreen, so games and video keep the whole picture (and direct scanout).
Variants {
  model: (Config.get("appearance.screenCorners") || 0) > 0 ? Quickshell.screens : []

  Scope {
    id: screenScope
    required property ShellScreen modelData
    readonly property var monitor: Hyprland.monitors.values.find(m => m.name === modelData.name) || null
    readonly property bool fullscreen: !!monitor && !!monitor.activeWorkspace && monitor.activeWorkspace.hasFullscreen

    Variants {
      model: [0, 1, 2, 3]

      PanelWindow {
        id: cornerWindow
        required property int modelData
        readonly property int size: Config.get("appearance.screenCorners") || 0
        screen: screenScope.modelData
        visible: !screenScope.fullscreen
        anchors {
          top: modelData === 0 || modelData === 1
          bottom: modelData === 2 || modelData === 3
          left: modelData === 0 || modelData === 3
          right: modelData === 1 || modelData === 2
        }
        implicitWidth: size
        implicitHeight: size
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        mask: Region {}
        WlrLayershell.namespace: "hyprazur-corners"
        WlrLayershell.layer: WlrLayer.Overlay

        ScreenCorner { size: cornerWindow.size; corner: cornerWindow.modelData }
      }
    }
  }
}
