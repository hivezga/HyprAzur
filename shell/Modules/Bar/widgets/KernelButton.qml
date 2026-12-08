import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Components
import qs.Services
import ".."

// Whether the anti-cheat (EAC) kernel is running (only on computers that have one).
// Click asks before restarting into it, or back to the usual kernel.
HoverButton {
  id: root
  property var bar: null
  readonly property bool vertical: bar ? bar.vertical : false
  readonly property bool shown: Kernel.available
  readonly property color tint: Kernel.eac ? Theme.green : Kernel.next ? Theme.yellow : Theme.foregroundDim

  implicitWidth: vertical ? (bar ? bar.inner : 28) + 2 : grid.implicitWidth + 14
  implicitHeight: vertical ? grid.implicitHeight + 10 : (bar ? bar.inner : 28)
  accessibleName: "EAC kernel " + (Kernel.eac ? "enabled" : "disabled")
  active: ask.visible
  onClicked: { Kernel.refresh(); ask.visible = !ask.visible }

  GridLayout {
    id: grid
    anchors.centerIn: parent
    flow: root.vertical ? GridLayout.LeftToRight : GridLayout.TopToBottom
    columns: root.vertical ? 1 : -1
    rows: root.vertical ? -1 : 1
    columnSpacing: 4
    rowSpacing: 0
    Glyph { Layout.alignment: Qt.AlignHCenter; text: Kernel.eac ? "󰕥" : "󰦞"; size: Theme.fontMd; color: root.tint }
    StyledText { Layout.alignment: Qt.AlignHCenter; text: "EAC"; color: root.tint; font.pixelSize: Theme.fontXs + 1; font.weight: Font.DemiBold }
  }
  BarTooltip {
    bar: root.bar
    active: !ask.visible
    title: Kernel.eac ? "EAC: enabled" : Kernel.next ? "EAC: on the next restart" : "EAC: disabled"
    text: "Kernel " + Kernel.release
  }

  BarMenu {
    id: ask
    bar: root.bar
    target: root
    visible: false
    implicitWidth: box.width
    implicitHeight: box.height
    onDismissed: visible = false

    Rectangle {
      id: box
      width: 300
      height: col.implicitHeight + 24
      radius: Theme.radius
      color: Theme.surfaceStrong
      border.width: 1
      border.color: Theme.border

      ColumnLayout {
        id: col
        x: 12; y: 12
        width: box.width - 24
        spacing: 6
        StyledText {
          Layout.fillWidth: true
          text: Kernel.eac ? "Restart on the usual kernel?" : "Restart into the EAC kernel?"
          font.weight: Font.DemiBold
          wrapMode: Text.Wrap
        }
        StyledText {
          Layout.fillWidth: true
          text: Kernel.eac ? "Anti-cheat games stop working until you switch back. Open apps are closed."
                : Kernel.next ? "It is already selected for the next restart. Open apps are closed."
                : "You are asked for your password. Only this one start uses it: the restart after is back on the usual kernel. Open apps are closed."
          color: Theme.foregroundDim
          font.pixelSize: Theme.fontSm
          wrapMode: Text.Wrap
        }
        RowLayout {
          Layout.topMargin: 4
          Layout.alignment: Qt.AlignRight
          spacing: 6
          PushButton { text: "Cancel"; onClicked: ask.visible = false }
          PushButton {
            text: "Restart"
            primary: true
            onClicked: {
              ask.visible = false
              if (Kernel.eac) Cli.hyprazur(["power", "reboot"])
              else Kernel.restartIntoEac()
            }
          }
        }
      }
    }
  }
}
