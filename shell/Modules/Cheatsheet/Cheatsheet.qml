import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Components
import qs.Services

// SUPER + K: every keybinding with a description, grouped and searchable.
Scope {
  id: root

  property var binds: []
  property string query: ""

  readonly property var groups: {
    const q = query.trim().toLowerCase()
    const order = ["Apps", "Windows", "Workspaces", "Shell & menus", "Capture", "Media", "Other"]
    const out = {}
    for (const b of binds) {
      if (q && !(b.keys + " " + b.desc).toLowerCase().includes(q)) continue
      const g = categorize(b)
      if (!out[g]) out[g] = []
      if (!out[g].some(x => x.desc === b.desc && x.keys === b.keys)) out[g].push(b)
    }
    return order.filter(g => out[g]).map(g => ({ name: g, binds: out[g] }))
  }

  function categorize(b) {
    const d = b.desc.toLowerCase()
    const k = b.keys
    if (/^pin /.test(d)) return "Windows"
    if (/workspace|scratchpad/.test(d)) return "Workspaces"
    if (/screenshot|record|color picker|ocr|text from screen/.test(d)) return "Capture"
    if (/volume|mute|track|play|brightness/.test(d)) return "Media"
    if (/terminal|browser|file manager|editor|btop|drop-down/.test(d)) return "Apps"
    if (/launcher|menu|panel|picker|cheatsheet|keybind|notification|disturb|bar|lock|nightlight|idle|calendar|clipboard/.test(d)) return "Shell & menus"
    if (/window|focus|swap|float|fullscreen|maximize|split|group|tab|pin|resize|gaps|transparen|zoom|monitor/.test(d) || /SUPER/.test(k)) return "Windows"
    return "Other"
  }

  Process {
    id: load
    command: [Paths.cli, "keys"]
    stdout: StdioCollector {
      onStreamFinished: root.binds = text.split("\n").filter(l => l.includes("\t")).map(l => {
        const [keys, desc] = l.split("\t")
        return { keys: keys, desc: desc }
      })
    }
  }

  Connections {
    target: ShellState
    function onCheatsheetOpenChanged() {
      if (ShellState.cheatsheetOpen) {
        if (!root.closing) root.onScreen = ShellState.targetScreenName()
        root.closing = false
        root.query = ""
        load.running = true
      } else {
        root.closing = true
        closeTimer.restart()
      }
    }
  }
  property string onScreen: ""
  // Stays up a moment after closing so it can fade out.
  property bool closing: false
  Timer { id: closeTimer; interval: Theme.animExit + 20; onTriggered: root.closing = false }

  LazyLoader {
    active: ShellState.cheatsheetOpen || root.closing

    PanelWindow {
      screen: ShellState.screenNamed(root.onScreen)
      anchors { top: true; bottom: true; left: true; right: true }
      exclusiveZone: -1
      color: "transparent"
      WlrLayershell.namespace: "hyprazur-cheatsheet"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

      Rectangle {
        anchors.fill: parent
        color: Theme.alpha(Theme.backgroundDarker, 0.4)
        opacity: 0
        Component.onCompleted: opacity = Qt.binding(() => ShellState.cheatsheetOpen ? 1 : 0)
        Behavior on opacity { NumberAnimation { duration: ShellState.cheatsheetOpen ? Theme.anim : Theme.animExit } }
        MouseArea { anchors.fill: parent; onClicked: ShellState.cheatsheetOpen = false }
      }

      Card {
        shadow: true
        anchors.centerIn: parent
        // Same entrance and exit as the launcher.
        opacity: 0
        scale: 0.96
        Component.onCompleted: {
          opacity = Qt.binding(() => ShellState.cheatsheetOpen ? 1 : 0)
          scale = Qt.binding(() => ShellState.cheatsheetOpen ? 1 : 0.97)
        }
        Behavior on opacity { NumberAnimation { duration: ShellState.cheatsheetOpen ? Theme.anim : Theme.animExit; easing.type: ShellState.cheatsheetOpen ? Theme.easing : Theme.easingExit } }
        Behavior on scale { NumberAnimation { duration: ShellState.cheatsheetOpen ? Theme.animSlow : Theme.animExit; easing.type: ShellState.cheatsheetOpen ? Theme.easingEmphasized : Theme.easingExit; easing.overshoot: Theme.overshoot * 0.6 } }
        width: Math.min(parent.width - 100, 1500)
        height: Math.min(parent.height - 100, 900)
        color: Theme.surfaceStrong
        MouseArea { anchors.fill: parent }

        ColumnLayout {
          anchors.fill: parent
          anchors.margins: Theme.padLg + 4
          spacing: Theme.pad

          RowLayout {
            Layout.fillWidth: true
            spacing: Theme.pad
            Glyph { text: "󰌌"; color: Theme.accent; size: 24 }
            StyledText { text: "Keybindings"; font.pixelSize: Theme.fontXl; font.weight: Font.Bold }
            Item { Layout.fillWidth: true }
            SearchField {
              Layout.preferredWidth: 360
              icon: "󰍉"
              placeholder: "Filter…"
              text: root.query
              input.onTextChanged: root.query = input.text
              Component.onCompleted: input.forceActiveFocus()
              input.Keys.onEscapePressed: {
                if (root.query) root.query = ""
                else ShellState.cheatsheetOpen = false
              }
            }
          }

          Flickable {
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentHeight: flow.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Flow {
              id: flow
              width: parent.width
              spacing: Theme.padLg

              Repeater {
                model: root.groups

                ColumnLayout {
                  id: group
                  required property var modelData
                  width: (flow.width - 2 * Theme.padLg) / 3
                  spacing: 4

                  SectionLabel { text: group.modelData.name; color: Theme.accent; Layout.bottomMargin: 4 }

                  Repeater {
                    model: group.modelData.binds
                    RowLayout {
                      required property var modelData
                      Layout.fillWidth: true
                      spacing: 10

                      Row {
                        spacing: 3
                        Repeater {
                          model: parent.parent.modelData.keys.split(" + ")
                          Rectangle {
                            required property string modelData
                            width: Math.max(22, keyLabel.implicitWidth + 12)
                            height: 22
                            radius: 5
                            color: Theme.alpha(Theme.foreground, 0.08)
                            border.width: 1
                            border.color: Theme.border
                            StyledText {
                              id: keyLabel
                              anchors.centerIn: parent
                              text: parent.modelData
                              font.pixelSize: Theme.fontXs
                              font.weight: Font.DemiBold
                            }
                          }
                        }
                      }
                      StyledText {
                        Layout.fillWidth: true
                        text: parent.modelData.desc
                        font.pixelSize: Theme.fontSm
                        color: Theme.foregroundDim
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
