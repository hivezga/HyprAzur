import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import qs.Commons

// Desktop wallpaper on every monitor. A new one grows out of the pointer as a circle
// (or crossfades: System Settings > Appearance > Wallpaper transition).
// `hyprazur bg set <file>` tells it via IPC (wallpaper.set).
Scope {
  id: root

  property string source: ""
  // Where the pointer was when the wallpaper changed, in global layout coordinates.
  property point origin: Qt.point(-1, -1)
  readonly property bool grow: Config.get("appearance.wallpaperTransition") !== "fade"

  function refresh() { resolve.running = true }

  Process {
    id: resolve
    running: true
    command: ["readlink", "-f", Paths.background]
    stdout: StdioCollector {
      onStreamFinished: { const p = text.trim(); if (p) root.source = p }
    }
  }

  // Ask Hyprland where the pointer is, then switch.
  property string pending: ""
  Process {
    id: cursor
    command: ["hyprctl", "cursorpos", "-j"]
    stdout: StdioCollector {
      onStreamFinished: {
        try { const c = JSON.parse(text); root.origin = Qt.point(c.x, c.y) } catch (e) { root.origin = Qt.point(-1, -1) }
        root.source = root.pending
      }
    }
  }

  IpcHandler {
    target: "wallpaper"
    function set(path: string): string {
      // `hyprazur bg set` resolves and checks the file; anything else must at least be a full path.
      if (!path.startsWith("/")) return "needs a full path to a picture: " + path
      if (!root.grow || Theme.reduceMotion || root.source === "") { root.source = path; return "" }
      root.pending = path
      cursor.running = true
      return ""
    }
    function reload(): void { root.refresh() }
  }

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: window
      required property ShellScreen modelData
      screen: modelData
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      color: Theme.backgroundDarker
      WlrLayershell.namespace: "hyprazur-wallpaper"
      WlrLayershell.layer: WlrLayer.Background

      // The pointer, on this screen (or the nearest point of this screen's edge, so the
      // wave carries on across monitors); the middle if there's no pointer position.
      readonly property point localOrigin: root.origin.x < 0 ? Qt.point(width / 2, height / 2)
        : Qt.point(Math.max(0, Math.min(width, root.origin.x - modelData.x)), Math.max(0, Math.min(height, root.origin.y - modelData.y)))
      readonly property real farthest: Math.max(
        Math.hypot(localOrigin.x, localOrigin.y), Math.hypot(width - localOrigin.x, localOrigin.y),
        Math.hypot(localOrigin.x, height - localOrigin.y), Math.hypot(width - localOrigin.x, height - localOrigin.y)) + 2

      // The old picture stays underneath while the new one is revealed over it.
      Image {
        id: back
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        sourceSize.width: parent.width
        sourceSize.height: parent.height
      }

      // The new picture, seen through a circle that grows from the pointer.
      ClippingRectangle {
        id: reveal
        property real r: 0
        property point at: window.localOrigin
        x: at.x - r
        y: at.y - r
        width: 2 * r
        height: 2 * r
        radius: r
        color: "transparent"

        Image {
          id: front
          x: -reveal.x
          y: -reveal.y
          width: window.width
          height: window.height
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
          sourceSize.width: window.width
          sourceSize.height: window.height
          opacity: 0
          onStatusChanged: if (status === Image.Ready) show.restart()
        }
      }

      Connections {
        target: root
        function onSourceChanged() {
          show.stop()
          reveal.at = window.localOrigin
          const growing = root.grow && !Theme.reduceMotion && back.source != ""
          reveal.r = growing ? 0 : window.farthest
          front.opacity = growing ? 1 : 0
          front.source = root.source ? "file://" + root.source : ""
        }
      }
      Component.onCompleted: if (root.source) { reveal.r = farthest; front.source = "file://" + root.source }

      SequentialAnimation {
        id: show
        ParallelAnimation {
          NumberAnimation {
            target: reveal; property: "r"; to: window.farthest
            duration: root.grow && !Theme.reduceMotion && reveal.r < window.farthest ? Theme.animSlow * 2.4 : 0
            easing.type: Easing.InOutCubic
          }
          NumberAnimation { target: front; property: "opacity"; to: 1; duration: front.opacity < 1 ? Theme.animSlow * 2 : 0; easing.type: Easing.InOutQuad }
        }
        ScriptAction {
          script: {
            back.source = front.source
            reveal.r = Qt.binding(() => window.farthest)      // keeps covering if the screen changes size
          }
        }
      }
    }
  }
}
