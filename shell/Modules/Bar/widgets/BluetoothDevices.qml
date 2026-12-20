import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Components
import qs.Services
import ".."

// Connected Bluetooth devices (headset, controller, mouse…), each with its battery
// when the device reports one. Click for the Bluetooth panel, right-click to switch
// the audio device. Hidden while nothing is connected.
HoverButton {
  id: root
  property var bar: null
  readonly property bool vertical: bar ? bar.vertical : false
  readonly property bool shown: Bt.enabled && Bt.connected.length > 0

  implicitWidth: vertical ? (bar ? bar.inner : 28) + 2 : grid.implicitWidth + 16
  implicitHeight: vertical ? grid.implicitHeight + 10 : (bar ? bar.inner : 28)
  active: ShellState.panel === "bluetooth"
  onClicked: ShellState.togglePanel("bluetooth")
  onRightClicked: ShellState.toggleLauncher("audio")

  function battery(d) { return d.batteryAvailable ? Math.round(d.battery * 100) : -1 }
  function plain(s) { return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }

  GridLayout {
    id: grid
    anchors.centerIn: parent
    flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
    columnSpacing: 10
    rowSpacing: 6

    Repeater {
      model: Bt.connected
      GridLayout {
        id: chip
        required property var modelData
        readonly property int level: root.battery(modelData)
        flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
        columnSpacing: 4
        rowSpacing: 0
        Glyph {
          Layout.alignment: Qt.AlignHCenter
          text: Bt.deviceIcon(chip.modelData)
          size: Theme.fontMd
          color: Theme.blue
        }
        StyledText {
          Layout.alignment: Qt.AlignHCenter
          visible: chip.level >= 0
          text: chip.level + (root.vertical ? "" : "%")
          font.pixelSize: root.vertical ? Theme.fontXs : Theme.fontSm
          color: chip.level <= 15 ? Theme.red : Theme.foregroundDim
        }
      }
    }
  }

  BarTooltip {
    bar: root.bar
    title: Bt.connected.length === 1 ? "Bluetooth device" : Bt.connected.length + " Bluetooth devices"
    text: Bt.connected.map(d => {
      const b = root.battery(d)
      return root.plain(d.name || d.address) + (b >= 0 ? " · " + b + "%" : "")
    }).join("<br>") + "<br><i>Click for Bluetooth · right-click to switch audio</i>"
  }
}
