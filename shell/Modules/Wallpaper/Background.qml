import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons

// Desktop wallpaper on every monitor, crossfading on change.
// `hyprazur bg set <file>` tells it via IPC (wallpaper.set).
Scope {
  id: root

  property string source: ""

  function refresh() { resolve.running = true }

  Process {
    id: resolve
    running: true
    command: ["readlink", "-f", Paths.background]
    stdout: StdioCollector {
      onStreamFinished: { const p = text.trim(); if (p) root.source = p }
    }
  }

  IpcHandler {
    target: "wallpaper"
    function set(path: string): void { root.source = path }
    function reload(): void { root.refresh() }
  }

  Variants {
    model: Quickshell.screens

    PanelWindow {
      required property ShellScreen modelData
      screen: modelData
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      color: Theme.backgroundDarker
      WlrLayershell.namespace: "hyprazur-wallpaper"
      WlrLayershell.layer: WlrLayer.Background

      // Two images: the new one fades in over the old, then they swap roles.
      Image {
        id: back
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        sourceSize.width: parent.width
        sourceSize.height: parent.height
      }
      Image {
        id: front
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        sourceSize.width: parent.width
        sourceSize.height: parent.height
        opacity: 0
        source: root.source ? "file://" + root.source : ""
        onStatusChanged: if (status === Image.Ready) fade.restart()
      }
      SequentialAnimation {
        id: fade
        NumberAnimation { target: front; property: "opacity"; from: 0; to: 1; duration: Theme.animSlow * 2; easing.type: Easing.InOutQuad }
        ScriptAction { script: { back.source = front.source; front.opacity = 0 } }
      }
    }
  }
}
