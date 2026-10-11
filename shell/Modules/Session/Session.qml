import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Components
import qs.Services

// The session menu (power button, SUPER + ESCAPE): a calm full-screen overlay
// with you in the middle and five big buttons. Log out, restart and shut down
// ask for a second press, so a stray click can't end your session.
Scope {
  id: root

  readonly property bool open: ShellState.sessionOpen
  property int selected: 0
  property int armed: -1          // a button waiting for its confirming press
  property string uptime: ""

  readonly property var actions: [
    { key: "L", label: "Lock", icon: "󰌾", cmd: "lock", confirm: false },
    { key: "S", label: "Sleep", icon: "󰤄", cmd: "suspend", confirm: false },
    { key: "O", label: "Log out", icon: "󰍃", cmd: "logout", confirm: true },
    { key: "R", label: "Restart", icon: "󰜉", cmd: "reboot", confirm: true },
    { key: "P", label: "Shut down", icon: "󰐥", cmd: "poweroff", confirm: true, danger: true }
  ].filter(a => a.cmd !== "suspend" || Power.canSuspend)

  property string onScreen: ""
  onOpenChanged: {
    if (open) { if (!closing) onScreen = ShellState.targetScreenName(); closing = false; updating.running = true; restartCheck.running = true; selected = 0; armed = -1; uptimeFile.reload() }
    else { closing = true; closeTimer.restart() }
  }

  function activate(i) {
    const a = actions[i]
    if (!a) return
    if (a.confirm && armed !== i) { armed = i; selected = i; disarm.restart(); return }
    ShellState.sessionOpen = false
    // Let the overlay fade before locking or leaving.
    Quickshell.execDetached(["sh", "-c", `sleep 0.15; "${Paths.cli}" power ${a.cmd}`])
  }
  Timer { id: disarm; interval: 3000; onTriggered: root.armed = -1 }

  // A package update in progress (pacman's lock): say so before anyone restarts.
  property bool packagesBusy: false
  Process {
    id: updating
    command: ["test", "-e", "/var/lib/pacman/db.lck"]
    onExited: code => root.packagesBusy = code === 0
  }
  // An update that only a restart finishes (a new NVIDIA driver, kernel): say why, so
  // nobody logs out into a session that can't start.
  property string restartReason: ""
  Process {
    id: restartCheck
    command: [Paths.cli, "restart-needed"]
    stdout: StdioCollector { onStreamFinished: root.restartReason = text.trim() }
  }

  FileView {
    id: uptimeFile
    path: "/proc/uptime"
    onLoaded: {
      const s = Math.floor(parseFloat(text().split(" ")[0]))
      const d = Math.floor(s / 86400), h = Math.floor(s % 86400 / 3600), m = Math.floor(s % 3600 / 60)
      root.uptime = "Up " + (d ? d + "d " : "") + (h ? h + "h " : "") + m + "m"
    }
  }

  property bool closing: false
  Timer { id: closeTimer; interval: Theme.animExit + 20; onTriggered: root.closing = false }

  LazyLoader {
    active: root.open || root.closing

    PanelWindow {
      id: window
      screen: ShellState.screenNamed(root.onScreen)
      anchors { top: true; bottom: true; left: true; right: true }
      exclusiveZone: -1
      color: "transparent"
      WlrLayershell.namespace: "hyprazur-launcher"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

      // Dim, blurred backdrop (Hyprland blurs this namespace); click it to close.
      Rectangle {
        anchors.fill: parent
        color: Theme.alpha(Theme.backgroundDarker, 0.62)
        opacity: 0
        Component.onCompleted: opacity = Qt.binding(() => root.open ? 1 : 0)
        Behavior on opacity { NumberAnimation { duration: root.open ? Theme.anim : Theme.animExit; easing.type: Theme.easing } }
        MouseArea { anchors.fill: parent; onClicked: ShellState.sessionOpen = false }
      }

      Item {
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
          const k = event.key
          if (k === Qt.Key_Escape) ShellState.sessionOpen = false
          else if (k === Qt.Key_Left || k === Qt.Key_Backtab) root.selected = (root.selected + root.actions.length - 1) % root.actions.length
          else if (k === Qt.Key_Right || k === Qt.Key_Tab) root.selected = (root.selected + 1) % root.actions.length
          else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) root.activate(root.selected)
          else {
            const i = root.actions.findIndex(a => a.key === event.text.toUpperCase())
            if (i < 0) return
            root.activate(i)
          }
          event.accepted = true
        }
      }

      ColumnLayout {
        anchors.centerIn: parent
        spacing: 0
        opacity: 0
        scale: 0.96
        Component.onCompleted: { opacity = Qt.binding(() => root.open ? 1 : 0); scale = Qt.binding(() => root.open ? 1 : 0.97) }
        Behavior on opacity { NumberAnimation { duration: root.open ? Theme.anim : Theme.animExit } }
        Behavior on scale { NumberAnimation { duration: Theme.animSlow; easing.type: Theme.easingEmphasized; easing.overshoot: Theme.overshoot } }

        Avatar { Layout.alignment: Qt.AlignHCenter; size: 112 }
        StyledText {
          Layout.alignment: Qt.AlignHCenter
          Layout.topMargin: 16
          text: Account.name
          font.pixelSize: Theme.fontXl + 4
          font.weight: Font.Bold
        }
        StyledText {
          Layout.alignment: Qt.AlignHCenter
          Layout.topMargin: 4
          text: root.uptime + "  ·  " + Account.user
          font.pixelSize: Theme.fontSm + 1
          color: Theme.foregroundDim
        }
        StyledText {
          Layout.alignment: Qt.AlignHCenter
          Layout.topMargin: 14
          visible: root.packagesBusy
          text: "󰏗  Packages are being updated: wait before restarting or shutting down"
          font.pixelSize: Theme.fontSm + 1
          color: Theme.orange
        }
        StyledText {
          Layout.alignment: Qt.AlignHCenter
          Layout.maximumWidth: 720
          Layout.topMargin: 14
          visible: !root.packagesBusy && root.restartReason !== ""
          text: "󰜉  " + root.restartReason
          wrapMode: Text.WordWrap
          horizontalAlignment: Text.AlignHCenter
          font.pixelSize: Theme.fontSm + 1
          color: Theme.orange
        }

        RowLayout {
          Layout.alignment: Qt.AlignHCenter
          Layout.topMargin: 48
          spacing: 28

          Repeater {
            model: root.actions
            ColumnLayout {
              id: action
              required property var modelData
              required property int index
              readonly property bool isSelected: root.selected === index
              readonly property bool isArmed: root.armed === index
              readonly property color tint: modelData.danger || isArmed ? Theme.red : Theme.accent
              spacing: 12

              // Arrive one after another.
              opacity: 0
              transform: Translate { id: rise; y: 18 }
              SequentialAnimation {
                running: true
                PauseAnimation { duration: 60 + action.index * Theme.stagger * 2 }
                ParallelAnimation {
                  NumberAnimation { target: action; property: "opacity"; to: 1; duration: Theme.anim; easing.type: Theme.easing }
                  NumberAnimation { target: rise; property: "y"; to: 0; duration: Theme.animSlow; easing.type: Theme.easingEmphasized; easing.overshoot: Theme.overshoot }
                }
              }

              Rectangle {
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: 104
                implicitHeight: 104
                radius: 52
                color: action.isArmed ? Theme.alpha(Theme.red, 0.85)
                     : action.isSelected ? Theme.alpha(action.tint, 0.22) : Theme.alpha(Theme.background, 0.72)
                border.width: action.isSelected ? 2 : 1
                border.color: action.isSelected ? action.tint : Theme.border
                scale: press.pressed ? 0.94 : action.isSelected ? 1.06 : 1
                Behavior on color { ColorAnimation { duration: Theme.anim } }
                Behavior on scale { NumberAnimation { duration: Theme.anim; easing.type: Theme.easingEmphasized; easing.overshoot: Theme.overshoot } }

                Glyph {
                  anchors.centerIn: parent
                  text: action.modelData.icon
                  size: 36
                  color: action.isArmed ? Theme.onAccent : action.isSelected ? action.tint : Theme.foreground
                }
                MouseArea {
                  id: press
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onEntered: root.selected = action.index
                  onClicked: root.activate(action.index)
                }
              }
              StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: action.isArmed ? "Press again" : action.modelData.label
                font.pixelSize: Theme.fontMd
                font.weight: action.isSelected ? Font.DemiBold : Font.Normal
                color: action.isArmed ? Theme.red : action.isSelected ? Theme.foreground : Theme.foregroundDim
              }
              Rectangle {
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: 22
                implicitHeight: 20
                radius: 5
                color: Theme.alpha(Theme.foreground, 0.08)
                opacity: action.isSelected ? 1 : 0.5
                StyledText { anchors.centerIn: parent; text: action.modelData.key; font.pixelSize: Theme.fontXs; color: Theme.foregroundDim }
              }
            }
          }
        }

        StyledText {
          Layout.alignment: Qt.AlignHCenter
          Layout.topMargin: 36
          text: root.armed >= 0 ? root.actions[root.armed].label + " — press again to confirm, Esc to cancel"
                                : "←/→ choose  ·  Enter or the letter to act  ·  Esc to cancel"
          font.pixelSize: Theme.fontSm
          color: root.armed >= 0 ? Theme.red : Theme.textMuted
        }
      }
    }
  }

  IpcHandler {
    target: "session"
    function open(): void { ShellState.openSession() }
    function close(): void { ShellState.sessionOpen = false }
  }
}
