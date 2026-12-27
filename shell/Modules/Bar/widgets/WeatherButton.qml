import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Components
import qs.Services
import ".."

// Current weather (icon + temperature); click for the forecast.
HoverButton {
  id: root
  property var bar: null
  readonly property bool vertical: bar ? bar.vertical : false

  implicitWidth: vertical ? (bar ? bar.inner : 28) + 2 : grid.implicitWidth + 18
  implicitHeight: vertical ? grid.implicitHeight + 10 : (bar ? bar.inner : 28)
  active: ShellState.panel === "weather"
  onClicked: ShellState.togglePanel("weather")

  Component.onCompleted: Weather.users++
  Component.onDestruction: Weather.users--

  GridLayout {
    id: grid
    anchors.centerIn: parent
    flow: root.vertical ? GridLayout.LeftToRight : GridLayout.TopToBottom
    columns: root.vertical ? 1 : -1
    rows: root.vertical ? -1 : 1
    columnSpacing: 6
    rowSpacing: 0
    Glyph { Layout.alignment: Qt.AlignHCenter; text: Weather.icon; size: Theme.fontMd + 1; color: Weather.ready ? Theme.yellow : Theme.foregroundDim }
    StyledText { Layout.alignment: Qt.AlignHCenter; text: Weather.temp; font.pixelSize: root.vertical ? Theme.fontXs : Theme.fontSm; font.weight: Font.DemiBold }
  }
  BarTooltip {
    bar: root.bar
    active: ShellState.panel !== "weather"
    title: Weather.ready ? Weather.summary + ", " + Math.round(Weather.now.temperature_2m) + Weather.unit : Weather.summary
    text: Weather.place.name ? Markup.plain(Weather.place.name) + (Weather.ready ? " · feels like " + Math.round(Weather.now.apparent_temperature) + "°" : "") : ""
  }
}
