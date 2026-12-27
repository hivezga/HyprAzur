import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Services

// With the island instead of the bar, nothing would keep windows from going under it (and it
// hides from those). An invisible strip keeps its place free, on each monitor it can be on.
Variants {
  model: Island.alone ? Quickshell.screens.filter(s => Island.covers(s.name)) : []

  PanelWindow {
    required property ShellScreen modelData
    screen: modelData
    anchors { top: true; left: true; right: true }
    implicitHeight: 1
    exclusiveZone: Island.space
    color: "transparent"
    // It takes no clicks.
    mask: Region {}

    WlrLayershell.namespace: "hyprazur-island-space"
    WlrLayershell.layer: WlrLayer.Bottom
  }
}
