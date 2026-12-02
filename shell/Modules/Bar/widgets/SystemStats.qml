import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Components
import qs.Services
import ".."

// Compact CPU / GPU readout; click opens btop. Stacks in a vertical bar.
HoverButton {
  id: root
  property var bar: null
  readonly property bool vertical: bar ? bar.vertical : false
  implicitWidth: vertical ? (bar ? bar.inner : 28) + 2 : grid.implicitWidth + 16
  implicitHeight: vertical ? grid.implicitHeight + 12 : (bar ? bar.inner : 28)
  onClicked: Cli.term(["btop"], { cls: "hyprazur.btop" })

  Component.onCompleted: Stats.users++
  Component.onDestruction: Stats.users--

  function heat(t) {
    return t >= 85 ? Theme.red : t >= 70 ? Theme.orange : Theme.foregroundDim
  }

  GridLayout {
    id: grid
    anchors.centerIn: parent
    flow: root.vertical ? GridLayout.LeftToRight : GridLayout.TopToBottom
    columns: root.vertical ? 1 : -1
    rows: root.vertical ? -1 : 1
    columnSpacing: 10
    rowSpacing: 4

    Repeater {
      model: [
        { glyph: "󰻠", tint: Theme.blue, value: Math.round(Stats.cpu * 100) + "%", heat: Stats.cpuTemp }
      ].concat(Stats.hasGpu ? [{ glyph: "󰢮", tint: Theme.green, value: Math.round(Stats.gpuTemp) + "°", heat: Stats.gpuTemp }] : [])
      GridLayout {
        required property var modelData
        Layout.alignment: Qt.AlignHCenter
        flow: root.vertical ? GridLayout.LeftToRight : GridLayout.TopToBottom
        columns: root.vertical ? 1 : -1
        rows: root.vertical ? -1 : 1
        columnSpacing: 4
        rowSpacing: 0
        Glyph { Layout.alignment: Qt.AlignHCenter; text: modelData.glyph; size: Theme.fontMd; color: modelData.tint }
        StyledText { Layout.alignment: Qt.AlignHCenter; text: modelData.value; font.pixelSize: root.vertical ? Theme.fontXs : Theme.fontSm; color: root.heat(modelData.heat) }
      }
    }
  }
  BarTooltip {
    bar: root.bar
    title: "System"
    text: `CPU ${Math.round(Stats.cpu * 100)}% · ${Math.round(Stats.cpuTemp)} °C<br>${Stats.hasGpu ? `GPU ${Math.round(Stats.gpu * 100)}% · ${Math.round(Stats.gpuTemp)} °C · ${Stats.vramUsedGiB.toFixed(1)} GiB VRAM<br>` : ""}Memory ${Stats.memUsedGiB.toFixed(1)} GiB (${Math.round(Stats.mem * 100)}%)`
  }
}
