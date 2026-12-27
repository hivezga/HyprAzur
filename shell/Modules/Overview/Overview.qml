import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import qs.Commons
import qs.Components
import qs.Services

// Workspace overview (SUPER + D): this screen's workspaces with live pictures of their
// windows. Click a window to go to it, a workspace to switch, drag a window onto
// another workspace to move it there. Arrows / numbers + Enter from the keyboard.
// Windows are captured only while the overview is open (cheap when closed, on NVIDIA too).
Scope {
  id: root

  readonly property bool open: ShellState.overviewOpen
  property string onScreen: ""
  property bool closing: false
  property int selected: 0
  onOpenChanged: {
    if (open) {
      if (!closing) onScreen = ShellState.targetScreenName()
      closing = false
      Hyprland.refreshToplevels()
      Hyprland.refreshWorkspaces()
      selected = Math.max(0, workspaces.findIndex(w => monitor && monitor.activeWorkspace && w.id === monitor.activeWorkspace.id))
    } else {
      closing = true
      closeTimer.restart()
    }
  }
  Timer { id: closeTimer; interval: Theme.animExit + 20; onTriggered: root.closing = false }

  readonly property var monitor: Hyprland.monitors.values.find(m => m.name === onScreen) || null
  // Normal workspaces on this screen, then one empty one to drop windows onto.
  readonly property var workspaces: {
    const own = Hyprland.workspaces.values.filter(w => w.id > 0 && w.monitor && w.monitor.name === onScreen).sort((a, b) => a.id - b.id)
    const used = Hyprland.workspaces.values.map(w => w.id)
    let next = 1
    while (used.indexOf(next) >= 0) next++
    return own.concat([{ id: next, empty: true }])
  }

  function go(ws) {
    Hyprland.dispatch(`hl.dsp.focus({ workspace = "${ws.id}" })`)
    ShellState.overviewOpen = false
  }
  function focusWindow(address) {
    Hyprland.dispatch(`hl.dsp.focus({ window = "address:0x${address}" })`)
    ShellState.overviewOpen = false
  }
  function moveWindow(address, wsId) {
    Hyprland.dispatch(`hl.dsp.window.move({ window = "address:0x${address}", workspace = "${wsId}", follow = false })`)
    Hyprland.refreshToplevels()
  }

  LazyLoader {
    active: root.open || root.closing

    PanelWindow {
      id: window
      screen: ShellState.screenNamed(root.onScreen)
      anchors { top: true; bottom: true; left: true; right: true }
      exclusiveZone: -1
      color: "transparent"
      WlrLayershell.namespace: "hyprazur-overview"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

      // Monitor size in layout pixels (what window positions are measured in): scaled and
      // rotated, unlike the size Hyprland gives for the monitor.
      readonly property real monW: (screen ? screen.width : width) || 1920
      readonly property real monH: (screen ? screen.height : height) || 1080
      readonly property int columns: Math.min(root.workspaces.length, 4)
      readonly property real tileW: Math.min((width - 160 - (columns - 1) * 24) / Math.max(1, columns), width * 0.3)
      readonly property real tileH: tileW * monH / monW
      readonly property real zoom: tileW / monW

      Rectangle {
        anchors.fill: parent
        color: Theme.alpha(Theme.backgroundDarker, 0.55)
        opacity: 0
        Component.onCompleted: opacity = Qt.binding(() => root.open ? 1 : 0)
        Behavior on opacity { NumberAnimation { duration: root.open ? Theme.anim : Theme.animExit } }
        MouseArea { anchors.fill: parent; onClicked: ShellState.overviewOpen = false }
      }

      Item {
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
          const k = event.key, n = root.workspaces.length
          if (k === Qt.Key_Escape) ShellState.overviewOpen = false
          else if (k === Qt.Key_Right || k === Qt.Key_Tab) root.selected = (root.selected + 1) % n
          else if (k === Qt.Key_Left || k === Qt.Key_Backtab) root.selected = (root.selected + n - 1) % n
          else if (k === Qt.Key_Down) root.selected = Math.min(n - 1, root.selected + window.columns)
          else if (k === Qt.Key_Up) root.selected = Math.max(0, root.selected - window.columns)
          else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) root.go(root.workspaces[root.selected])
          else if (k >= Qt.Key_1 && k <= Qt.Key_9) {
            const ws = root.workspaces.find(w => w.id === k - Qt.Key_0)
            if (ws) root.go(ws)
          } else return
          event.accepted = true
        }
      }

      GridLayout {
        id: grid
        anchors.centerIn: parent
        columns: window.columns
        rowSpacing: 24
        columnSpacing: 24
        opacity: 0
        scale: 0.94
        Component.onCompleted: {
          opacity = Qt.binding(() => root.open ? 1 : 0)
          scale = Qt.binding(() => root.open ? 1 : 0.97)
        }
        Behavior on opacity { NumberAnimation { duration: root.open ? Theme.anim : Theme.animExit; easing.type: Theme.easing } }
        Behavior on scale { NumberAnimation { duration: root.open ? Theme.animSlow : Theme.animExit; easing.type: root.open ? Theme.easingEmphasized : Theme.easingExit; easing.overshoot: Theme.overshoot * 0.5 } }

        Repeater {
          model: root.workspaces

          Rectangle {
            id: tile
            required property var modelData
            required property int index
            readonly property bool current: !!root.monitor && !!root.monitor.activeWorkspace && root.monitor.activeWorkspace.id === modelData.id
            readonly property bool picked: index === root.selected
            Layout.preferredWidth: window.tileW
            Layout.preferredHeight: window.tileH
            radius: Theme.radiusLg
            color: Theme.alpha(Theme.backgroundDark, 0.85)
            border.width: picked || drop.containsDrag ? 2 : 1
            border.color: drop.containsDrag ? Theme.green : picked ? Theme.accent : current ? Theme.borderStrong : Theme.border
            Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

            // A dimmed copy of the wallpaper, so windows sit where they do on screen.
            ClippingRectangle {
              anchors.fill: parent
              anchors.margins: 1
              radius: tile.radius - 1
              color: "transparent"
              Image {
                anchors.fill: parent
                source: "file://" + Paths.background
                fillMode: Image.PreserveAspectCrop
                sourceSize.width: window.tileW
                asynchronous: true
                opacity: 0.35
              }
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              onEntered: root.selected = tile.index
              onClicked: root.go(tile.modelData)
            }
            DropArea {
              id: drop
              anchors.fill: parent
              keys: ["hyprazur-window"]
              onDropped: drag => { root.moveWindow(drag.source.address, tile.modelData.id); drag.accept() }
            }

            Repeater {
              model: tile.modelData.empty ? [] : tile.modelData.toplevels

              Item {
                id: win
                required property var modelData
                readonly property var ipc: modelData.lastIpcObject || ({})
                readonly property string address: String(ipc.address || modelData.address || "").replace(/^0x/, "")
                readonly property real wx: ((ipc.at || [0, 0])[0] - (root.monitor ? root.monitor.x : 0)) * window.zoom
                readonly property real wy: ((ipc.at || [0, 0])[1] - (root.monitor ? root.monitor.y : 0)) * window.zoom
                visible: !!ipc.size && !ipc.hidden
                x: wx
                y: wy
                // Most recently used on top, like on screen; the dragged one above all.
                z: area.drag.active ? 1000 : 500 - (ipc.focusHistoryID || 0)
                width: (ipc.size || [0, 0])[0] * window.zoom
                height: (ipc.size || [0, 0])[1] * window.zoom

                Drag.active: area.drag.active
                Drag.keys: ["hyprazur-window"]
                Drag.source: win
                Drag.hotSpot: Qt.point(width / 2, height / 2)

                ClippingRectangle {
                  anchors.fill: parent
                  radius: Math.max(2, Theme.radius * window.zoom * 2)
                  color: Theme.surfaceRaised
                  border.width: area.containsMouse ? 2 : 0
                  border.color: Theme.accent

                  ScreencopyView {
                    id: shot
                    anchors.fill: parent
                    // Live only while open: nothing is captured once it closes.
                    captureSource: root.open && win.modelData.wayland ? win.modelData.wayland : null
                    live: true
                  }
                  // Until the first frame (or if capture isn't allowed): the app's icon.
                  IconImage {
                    anchors.centerIn: parent
                    visible: !shot.hasContent
                    implicitSize: Math.min(parent.width, parent.height) * 0.4
                    source: Quickshell.iconPath(String(win.ipc.class || "").toLowerCase(), "application-x-executable")
                  }
                }

                MouseArea {
                  id: area
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                  drag.target: win
                  onEntered: root.selected = tile.index
                  onReleased: {
                    if (drag.active) win.Drag.drop()
                    // Back in place (the window moves for real if it was dropped on a workspace).
                    win.x = Qt.binding(() => win.wx)
                    win.y = Qt.binding(() => win.wy)
                  }
                  onClicked: if (!drag.active) root.focusWindow(win.address)
                }
              }
            }

            // Workspace number (a plus for the empty one at the end).
            Rectangle {
              anchors.left: parent.left
              anchors.top: parent.top
              anchors.margins: 8
              z: 2000
              width: Math.max(26, label.implicitWidth + 14)
              height: 24
              radius: 12
              color: tile.current ? Theme.accent : Theme.alpha(Theme.backgroundDarker, 0.8)
              StyledText {
                id: label
                anchors.centerIn: parent
                text: tile.modelData.empty ? "+" : tile.modelData.name || tile.modelData.id
                color: tile.current ? Theme.onAccent : Theme.foreground
                font.pixelSize: Theme.fontSm
                font.weight: Font.DemiBold
              }
            }
          }
        }
      }

      StyledText {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 48
        text: "Click a window to go to it · drag it onto another workspace · ←→ and Enter · Esc closes"
        color: Theme.foregroundDim
        font.pixelSize: Theme.fontSm
        opacity: grid.opacity
      }
    }
  }

  IpcHandler {
    target: "overview"
    function toggle(): void { ShellState.overviewOpen ? ShellState.overviewOpen = false : ShellState.openOverview() }
  }
}
