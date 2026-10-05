import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Components
import qs.Services

// Compact CPU / GPU readout; click opens btop.
HoverButton {
  id: root
  implicitWidth: row.implicitWidth + 16
  implicitHeight: 28
  onClicked: Cli.launch(["kitty", "--class", "hyprazur.btop", "-e", "btop"])

  Component.onCompleted: Stats.users++
  Component.onDestruction: Stats.users--

  function heat(t) {
    return t >= 85 ? Theme.red : t >= 70 ? Theme.orange : Theme.foregroundDim
  }

  RowLayout {
    id: row
    anchors.centerIn: parent
    spacing: 10

    RowLayout {
      spacing: 4
      Glyph { text: "󰻠"; size: Theme.fontMd; color: Theme.blue }
      StyledText { text: Math.round(Stats.cpu * 100) + "%"; font.pixelSize: Theme.fontSm; color: root.heat(Stats.cpuTemp) }
    }
    RowLayout {
      spacing: 4
      Glyph { text: "󰢮"; size: Theme.fontMd; color: Theme.green }
      StyledText { text: Math.round(Stats.gpuTemp) + "°"; font.pixelSize: Theme.fontSm; color: root.heat(Stats.gpuTemp) }
    }
  }
}
