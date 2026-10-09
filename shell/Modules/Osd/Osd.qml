import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Components
import qs.Services

// Volume / brightness on-screen display: a pill at the bottom of the focused monitor.
Scope {
  id: root

  property bool shown: false
  property string icon: ""
  property real value: 0
  property bool dim: false
  property bool ready: false

  function show(icon, value, dim) {
    if (!root.ready) return
    root.icon = icon
    root.value = value
    root.dim = dim
    if (!root.shown && !root.closing) root.onScreen = ShellState.focusedMonitor
    root.shown = true
    root.closing = false
    hideTimer.restart()
  }

  // Ignore the initial values PipeWire reports at startup.
  Timer { running: true; interval: 1500; onTriggered: root.ready = true }
  Timer { id: hideTimer; interval: Config.osd.timeout; onTriggered: { root.shown = false; root.closing = true; closeTimer.restart() } }
  // Fades out before the window goes away; stays on the screen it appeared on meanwhile.
  property bool closing: false
  property string onScreen: ""
  Timer { id: closeTimer; interval: Theme.animExit + 20; onTriggered: root.closing = false }

  Connections {
    target: Audio.sink ? Audio.sink.audio : null
    function onVolumesChanged() { root.show(Audio.icon(Audio.volume, Audio.muted), Audio.volume, Audio.muted) }
    function onMutedChanged() { root.show(Audio.icon(Audio.volume, Audio.muted), Audio.volume, Audio.muted) }
  }
  Connections {
    target: Audio.source ? Audio.source.audio : null
    function onMutedChanged() { root.show(Audio.micMuted ? "󰍭" : "󰍬", Audio.micVolume, Audio.micMuted) }
  }

  // `hyprazur brightness` reports the new level here (DDC/CI has no change events).
  IpcHandler {
    target: "osd"
    function brightness(percent: int): void { root.show("󰃠", percent / 100, false) }
  }

  LazyLoader {
    active: root.shown || root.closing

    PanelWindow {
      screen: ShellState.screenNamed(root.onScreen)
      anchors.bottom: true
      margins.bottom: 90
      implicitWidth: 340
      implicitHeight: 58
      exclusiveZone: 0
      color: "transparent"
      WlrLayershell.namespace: "hyprazur-osd"
      WlrLayershell.layer: WlrLayer.Overlay
      // Never take input: it must not block clicks.
      mask: Region {}

      Rectangle {
        id: pill
        anchors.fill: parent
        radius: height / 2
        color: Theme.surfaceStrong
        border.width: 1
        border.color: Theme.border
        opacity: 0
        scale: 0.9
        Component.onCompleted: {
          opacity = Qt.binding(() => root.shown ? 1 : 0)
          scale = Qt.binding(() => root.shown ? 1 : 0.94)
        }
        Behavior on opacity { NumberAnimation { duration: root.shown ? Theme.animFast : Theme.animExit; easing.type: root.shown ? Theme.easing : Theme.easingExit } }
        Behavior on scale { NumberAnimation { duration: root.shown ? Theme.anim : Theme.animExit; easing.type: root.shown ? Theme.easingEmphasized : Theme.easingExit; easing.overshoot: Theme.overshoot } }

        RowLayout {
          anchors.fill: parent
          anchors.leftMargin: 18
          anchors.rightMargin: 18
          spacing: 14

          Glyph { text: root.icon; size: 22; color: root.dim ? Theme.red : Theme.accent }

          Rectangle {
            Layout.fillWidth: true
            implicitHeight: 8
            radius: 4
            color: Theme.alpha(Theme.foreground, 0.12)
            Rectangle {
              width: parent.width * Math.max(0, Math.min(1, root.value))
              height: parent.height
              radius: 4
              color: root.dim ? Theme.muted : Theme.accent
              Behavior on width { NumberAnimation { duration: Theme.anim; easing.type: Theme.easing } }
            }
          }

          StyledText {
            Layout.preferredWidth: 46
            horizontalAlignment: Text.AlignRight
            text: Math.round(root.value * 100) + "%"
            font.weight: Font.DemiBold
          }
        }
      }
    }
  }
}
