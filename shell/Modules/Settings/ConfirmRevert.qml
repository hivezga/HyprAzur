import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Components
import qs.Services

// "Keep these display settings?" on every screen, with a countdown. If nobody
// answers, a systemd timer (set by the backend) reverts the change on its own, even
// if the shell or the screen went away.
Scope {
  id: root

  property int secondsLeft: 0
  readonly property bool active: Settings.confirmUntil > 0

  Timer {
    running: root.active
    interval: 250
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      root.secondsLeft = Math.max(0, Math.ceil((Settings.confirmUntil - Date.now()) / 1000))
      if (root.secondsLeft === 0) {
        Settings.confirmUntil = 0
        root.awaitRevert()
      }
    }
  }
  // The timer-driven revert rewrites settings.json: wait until it has, then re-read what
  // Hyprland runs with. Config's file watch normally sees the rewrite; re-reading every
  // half second covers a watch lost to the atomic rename. Gives up after 15 s.
  property string _before: ""
  property real _waitUntil: 0
  function awaitRevert() {
    _before = JSON.stringify(Config.user)
    _waitUntil = Date.now() + 15000
    revertWatch.start()
  }
  function checkReverted() {
    if (JSON.stringify(Config.user) === _before && Date.now() < _waitUntil) return
    revertWatch.stop()
    Settings.refresh()
  }
  Connections {
    target: Config
    enabled: revertWatch.running
    function onUserChanged() { root.checkReverted() }
  }
  Timer { id: revertWatch; interval: 500; repeat: true; onTriggered: { Config.reloadUser(); root.checkReverted() } }

  Variants {
    model: root.active ? Quickshell.screens : []

    PanelWindow {
      required property ShellScreen modelData
      screen: modelData
      anchors { top: true; bottom: true; left: true; right: true }
      exclusiveZone: -1
      color: Theme.alpha(Theme.backgroundDarker, 0.55)
      WlrLayershell.namespace: "hyprazur-confirm"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

      Card {
        anchors.centerIn: parent
        width: 420
        height: col.implicitHeight + 40
        color: Theme.surfaceStrong
        focus: true
        Keys.onEscapePressed: Settings.revertChange()
        Keys.onReturnPressed: Settings.confirmChange()

        ColumnLayout {
          id: col
          anchors.fill: parent
          anchors.margins: 20
          spacing: 12

          Glyph { Layout.alignment: Qt.AlignHCenter; text: "󰍹"; size: 34; color: Theme.accent }
          Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: "Keep these display settings?"
            color: Theme.foreground
            font.family: Theme.fontFamilyUi
            font.pixelSize: Theme.fontLg
            font.weight: Font.Bold
          }
          Text {
            textFormat: Text.PlainText
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: `Reverting to the previous settings in ${root.secondsLeft} s.`
            color: Theme.foregroundDim
            font.family: Theme.fontFamilyUi
            font.pixelSize: Theme.fontSm + 1
          }
          RowLayout {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 4
            spacing: 10
            PushButton { text: "Revert"; onClicked: Settings.revertChange() }
            PushButton { text: "Keep changes"; primary: true; onClicked: Settings.confirmChange() }
          }
        }
      }
    }
  }
}
